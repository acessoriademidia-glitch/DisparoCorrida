import SwiftUI
import UIKit
import DisparoCore

enum LinkKind: String, CaseIterable {
    case usb, wifi
}

/// De onde vem a imagem da tela, usada para reconhecer os corredores.
enum ImageSource: String, CaseIterable {
    case canon, iphone
}

final class AppModel: ObservableObject {
    let camera = VisionCamera()
    let canonScreen = CanonScreen()
    private let feed = CanonFeed()
    private let tracker = RunnerTracker()
    private var link: CameraLink?
    private var linkToken = 0
    private let store = UserDefaults.standard

    @Published var linkState: LinkState = .off
    @Published var armed = false { didSet { if armed { tracker.resetTracks() } } }
    @Published var people: [PersonBox] = []
    @Published var total = 0
    @Published var photos = 0
    @Published var misses = 0
    @Published var flash = false
    @Published var message: String?
    @Published var lastDelay: Double?
    @Published var fps = 0.0
    /// Largura dividida pela altura da imagem na tela.
    @Published var aspect = 1.5
    @Published var hasImage = false
    @Published var notice: String?

    @Published var source: ImageSource { didSet { if source != oldValue { save(source.rawValue, "source"); changeSource() } } }
    @Published var position: CameraPosition {
        didSet { save(position.rawValue, "position"); feed.position = position; clearImage() }
    }

    @Published var kind: LinkKind { didSet { save(kind.rawValue, "kind"); disconnect() } }
    @Published var address: String { didSet { save(address, "address") } }
    @Published var trigger: TriggerSettings { didSet { tracker.settings = trigger; saveTrigger() } }
    @Published var hold: Double { didSet { save(hold, "hold") } }
    @Published var autofocus: Bool { didSet { save(autofocus, "autofocus") } }
    @Published var zoom: Double { didSet { save(zoom, "zoom"); camera.setZoom(zoom) } }

    private var lastFrame = 0.0
    private var started = false

    init() {
        let d = UserDefaults.standard
        func number(_ key: String, _ fallback: Double) -> Double { d.object(forKey: key) as? Double ?? fallback }
        var t = TriggerSettings()
        t.mode = TriggerMode(rawValue: d.string(forKey: "mode") ?? "") ?? .line
        t.direction = TriggerDirection(rawValue: d.string(forKey: "direction") ?? "") ?? .both
        t.lineX = number("lineX", t.lineX)
        t.targetHeight = number("targetHeight", t.targetHeight)
        let from = ImageSource(rawValue: d.string(forKey: "source") ?? "") ?? .canon
        t.lead = number(AppModel.leadKey(from), AppModel.defaultLead(from))
        t.minHeight = number("minHeight", t.minHeight)
        t.cooldown = number("cooldown", t.cooldown)
        trigger = t
        source = from
        position = CameraPosition(rawValue: d.string(forKey: "position") ?? "") ?? .landscape
        kind = LinkKind(rawValue: d.string(forKey: "kind") ?? "") ?? .usb
        address = d.string(forKey: "address") ?? ""
        hold = number("hold", 0.05)
        autofocus = d.object(forKey: "autofocus") as? Bool ?? true
        zoom = number("zoom", 1)
        tracker.settings = t
        feed.position = position
    }

    func start() {
        guard !started else { return }
        started = true
        UIApplication.shared.isIdleTimerDisabled = true
        camera.onPeople = { [weak self] people, time in
            guard let self, self.source == .iphone else { return }
            self.hasImage = true
            self.frame(people, time)
        }
        feed.onResult = { [weak self] image, people, time in
            guard let self, self.source == .canon, self.linkState.isReady else { return }
            self.canonScreen.show(image)
            let shape = Double(image.size.width / max(image.size.height, 1))
            if abs(shape - self.aspect) > 0.01 { self.aspect = shape; self.tracker.aspect = shape }
            if !self.hasImage { self.hasImage = true }
            self.frame(people, time)
        }
        camera.onProblem = { [weak self] text in self?.message = text }
        camera.setZoom(zoom)
        applySource()
    }

    func scene(active: Bool) {
        guard started else { return }
        if active {
            applySource()
        } else {
            armed = false
            camera.stop()
            link?.setLiveView(false)
        }
    }

    // MARK: Imagem

    /// Só uma câmera trabalha por vez: com a imagem da Canon, a do iPhone fica desligada.
    private func applySource() {
        tracker.maxGap = source == .canon ? 0.9 : 0.5
        if source == .iphone {
            aspect = 16.0 / 9.0
            tracker.aspect = aspect
            link?.setLiveView(false)
            camera.start()
        } else {
            camera.stop()
            link?.setLiveView(true)
        }
    }

    private func changeSource() {
        armed = false
        message = nil
        // Cada imagem tem o seu atraso, por isso cada uma guarda a sua antecipação.
        trigger.lead = store.object(forKey: AppModel.leadKey(source)) as? Double ?? AppModel.defaultLead(source)
        aspect = 1.5
        tracker.aspect = aspect
        clearImage()
        if started { applySource() }
    }

    private func clearImage() {
        feed.reset()
        canonScreen.show(nil)
        tracker.resetTracks()
        people = []
        hasImage = false
        lastFrame = 0
        fps = 0
    }

    private static func leadKey(_ source: ImageSource) -> String { source == .canon ? "leadCanon" : "lead" }
    private static func defaultLead(_ source: ImageSource) -> Double { source == .canon ? 0.2 : 0.12 }

    // MARK: Conexão

    func connect() {
        disconnect()
        message = nil
        linkToken += 1
        let token = linkToken
        let new: CameraLink = kind == .usb ? USBCameraLink() : WiFiCameraLink(address: address)
        new.onState = { [weak self] state in
            guard let self, token == self.linkToken else { return }
            self.linkState = state
            if !state.isReady, self.source == .canon, self.hasImage { self.clearImage() }
        }
        new.onFrame = { [weak self] jpeg, time in
            guard let self, token == self.linkToken, self.source == .canon else { return }
            self.feed.push(jpeg, at: time)
        }
        new.onNotice = { [weak self] text in
            guard let self, token == self.linkToken else { return }
            self.notice = text
        }
        new.setLiveView(source == .canon)
        link = new
        new.connect()
    }

    func disconnect() {
        linkToken += 1
        link?.disconnect()
        link = nil
        linkState = .off
        notice = nil
        if source == .canon { clearImage() }
    }

    // MARK: Disparo

    func shoot() {
        blink()
        guard let link, linkState.isReady else { return } // modo ensaio: só pisca e conta
        link.shoot(hold: hold, autofocus: autofocus) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let delay):
                self.photos += 1
                self.lastDelay = delay
                self.message = nil
            case .failure(let error):
                self.misses += 1
                self.message = "Não disparou: \(error.localizedDescription)"
            }
        }
    }

    func resetCount() {
        tracker.resetCount()
        total = 0
        photos = 0
        misses = 0
    }

    private func frame(_ boxes: [PersonBox], _ time: Double) {
        if lastFrame > 0, time > lastFrame { fps += 0.1 * (1 / (time - lastFrame) - fps) }
        lastFrame = time
        people = boxes.filter { $0.height >= trigger.minHeight }
        guard armed else { return }
        let result = tracker.update(boxes, at: time)
        if result.crossed > 0 { total = tracker.total }
        if result.shouldShoot { shoot() }
    }

    private func blink() {
        flash = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in self?.flash = false }
    }

    private func save(_ value: Any, _ key: String) { store.set(value, forKey: key) }

    private func saveTrigger() {
        save(trigger.mode.rawValue, "mode")
        save(trigger.direction.rawValue, "direction")
        save(trigger.lineX, "lineX")
        save(trigger.targetHeight, "targetHeight")
        save(trigger.lead, AppModel.leadKey(source))
        save(trigger.minHeight, "minHeight")
        save(trigger.cooldown, "cooldown")
    }
}
