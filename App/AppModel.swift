import SwiftUI
import UIKit
import DisparoCore

enum LinkKind: String, CaseIterable {
    case usb, wifi
}

final class AppModel: ObservableObject {
    let camera = VisionCamera()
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
        t.lead = number("lead", t.lead)
        t.minHeight = number("minHeight", t.minHeight)
        t.cooldown = number("cooldown", t.cooldown)
        trigger = t
        kind = LinkKind(rawValue: d.string(forKey: "kind") ?? "") ?? .usb
        address = d.string(forKey: "address") ?? ""
        hold = number("hold", 0.05)
        autofocus = d.object(forKey: "autofocus") as? Bool ?? true
        zoom = number("zoom", 1)
        tracker.settings = t
    }

    func start() {
        guard !started else { return }
        started = true
        UIApplication.shared.isIdleTimerDisabled = true
        camera.onPeople = { [weak self] people, time in self?.frame(people, time) }
        camera.onProblem = { [weak self] text in self?.message = text }
        camera.setZoom(zoom)
        camera.start()
    }

    func scene(active: Bool) {
        guard started else { return }
        if active {
            camera.start()
        } else {
            armed = false
            camera.stop()
        }
    }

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
        }
        link = new
        new.connect()
    }

    func disconnect() {
        linkToken += 1
        link?.disconnect()
        link = nil
        linkState = .off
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
        save(trigger.lead, "lead")
        save(trigger.minHeight, "minHeight")
        save(trigger.cooldown, "cooldown")
    }
}
