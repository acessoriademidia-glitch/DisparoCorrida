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

/// Quando a Canon foca.
enum FocusStyle: String, CaseIterable {
    case continuous, onShot, off
}

/// Um corredor na tela e quanto falta para a foto dele.
struct RunnerMark: Identifiable, Equatable {
    let id: Int
    let box: PersonBox
    var seconds: Double?
    var done = false
}

struct ShotCard: Equatable {
    let number: Int
    let image: UIImage?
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
    @Published var armed = false {
        didSet {
            guard armed != oldValue else { return }
            if armed { tracker.resetTracks() }
            applyFocus()
        }
    }
    @Published var runners: [RunnerMark] = []
    @Published var card: ShotCard?
    @Published var focusState: FocusState = .off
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
    @Published var focus: FocusStyle { didSet { save(focus.rawValue, "focusStyle"); applyFocus() } }
    /// Cores claras e sólidas, para enxergar no sol.
    @Published var sun: Bool { didSet { save(sun, "sun") } }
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
        // Quem tinha desligado o foco na versão anterior continua com ele desligado.
        let before = d.object(forKey: "autofocus") as? Bool ?? true
        focus = FocusStyle(rawValue: d.string(forKey: "focusStyle") ?? "") ?? (before ? .continuous : .off)
        sun = d.bool(forKey: "sun")
        zoom = number("zoom", 1)
        tracker.settings = t
        feed.position = position
    }

    func start() {
        guard !started else { return }
        started = true
        UIApplication.shared.isIdleTimerDisabled = true
        camera.onPeople = { [weak self] people, shape, time in
            guard let self, self.source == .iphone else { return }
            self.shape(shape)
            self.hasImage = true
            self.frame(people, time)
        }
        feed.onResult = { [weak self] image, people, time in
            guard let self, self.source == .canon, self.linkState.isReady else { return }
            self.canonScreen.show(image)
            self.shape(Double(image.size.width / max(image.size.height, 1)))
            if !self.hasImage { self.hasImage = true }
            self.frame(people, time)
        }
        camera.onProblem = { [weak self] text in self?.message = text }
        camera.setZoom(zoom)
        applySource()
        #if targetEnvironment(simulator)
        demo()
        #endif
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

    /// A imagem mudou de formato (deitada ou em pé): as posições antigas não valem mais.
    private func shape(_ new: Double) {
        guard new > 0, abs(new - aspect) > 0.01 else { return }
        aspect = new
        tracker.aspect = new
        tracker.resetTracks()
        runners = []
    }

    /// Gira a imagem da Canon: deitada, em pé com o punho para cima, em pé com o punho para baixo.
    func turnImage() {
        let all = CameraPosition.allCases
        guard let now = all.firstIndex(of: position) else { return }
        position = all[(now + 1) % all.count]
    }

    private func applyFocus() {
        link?.setFocusHold(armed && focus == .continuous)
    }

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
        runners = []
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
        new.onFocus = { [weak self] state in
            guard let self, token == self.linkToken, self.focusState != state else { return }
            self.focusState = state
        }
        new.setLiveView(source == .canon)
        link = new
        applyFocus()
        new.connect()
    }

    func disconnect() {
        linkToken += 1
        link?.disconnect()
        link = nil
        linkState = .off
        notice = nil
        focusState = .off
        if source == .canon { clearImage() }
    }

    // MARK: Disparo

    func shoot() {
        blink()
        guard let link, linkState.isReady else { return } // modo ensaio: só pisca e conta
        // A miniatura é o que a Canon via na hora do disparo, não a foto do cartão.
        let seen = source == .canon ? canonScreen.image : nil
        link.shoot(hold: hold, autofocus: focus != .off) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let delay):
                self.photos += 1
                self.lastDelay = delay
                self.message = nil
                self.show(ShotCard(number: self.photos, image: seen))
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
        guard armed else {
            runners = boxes.filter { $0.height >= trigger.minHeight }.enumerated().map { RunnerMark(id: $0.offset, box: $0.element) }
            return
        }
        let result = tracker.update(boxes, at: time)
        runners = tracker.tracks.filter { $0.lastSeen == time }.map {
            RunnerMark(id: $0.id, box: $0.box, seconds: tracker.timeToPhoto($0), done: $0.fired)
        }
        if result.crossed > 0 { total = tracker.total }
        if result.shouldShoot { shoot() }
    }

    private func show(_ new: ShotCard) {
        card = new
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            if self?.card == new { self?.card = nil }
        }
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
