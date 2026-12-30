import Foundation
import DisparoCore
import QuartzCore

/// Canon EOS por Wi-Fi (CCAPI). Precisa da ativação feita uma vez no site da Canon.
final class WiFiCameraLink: CameraLink {
    var onState: ((LinkState) -> Void)?
    var onFrame: ((Data, Double) -> Void)?
    var onNotice: ((String?) -> Void)?
    var onFocus: ((FocusState) -> Void)?
    private var wantsLive = false
    private var liveToken = 0
    private var liveOn = false
    private var failures = 0
    private var wantsHold = false
    private var holding = false
    private var holdBusy = false
    private var holdBlocked = false
    private var originalFocus: String?
    private let address: String
    private var base: URL?
    private var shutter: CCAPIShutter?
    private var shooting = false
    private let session: URLSession

    init(address: String) {
        self.address = address
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 6
        c.waitsForConnectivity = false
        c.httpMaximumConnectionsPerHost = 1
        session = URLSession(configuration: c)
    }

    func connect() {
        guard let url = CCAPIShutter.baseURL(from: address) else {
            onState?(.failed("Digite o endereço que aparece na câmera"))
            return
        }
        base = url
        onState?(.working("Procurando em \(url.host ?? "")…"))
        request("GET", "/ccapi", nil) { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let error):
                self.onState?(.failed("Não respondeu: \(error.localizedDescription)"))
            case .success(let data):
                let found = CCAPIShutter(discovery: data)
                guard found.simplePath != nil || found.manualPath != nil else {
                    self.onState?(.failed("A câmera respondeu, mas sem o comando de disparo"))
                    return
                }
                self.shutter = found
                self.onState?(.ready("Canon · Wi-Fi"))
                if self.wantsLive { self.startLive() }
                if self.wantsHold { self.applyHold() }
            }
        }
    }

    // MARK: Foco contínuo

    func setFocusHold(_ on: Bool) {
        wantsHold = on
        holdBlocked = false
        applyHold()
    }

    private func applyHold() {
        guard let shutter, !shooting, !holdBusy else { return }
        if wantsHold {
            guard !holding, !holdBlocked else { return }
            guard let path = shutter.manualPath else {
                holdBlocked = true
                onFocus?(.unavailable)
                return
            }
            holdBusy = true
            useServo { [weak self] accepted in
                guard let self else { return }
                guard accepted else {
                    self.holdBusy = false
                    self.holdBlocked = true
                    self.onFocus?(.needsServo)
                    return
                }
                self.request(shutter.manualMethod, path, ["af": true, "action": "half_press"]) { result in
                    self.holdBusy = false
                    if case .success = result {
                        self.holding = true
                        self.onFocus?(.following)
                    } else {
                        self.holdBlocked = true
                        self.onFocus?(.unavailable)
                    }
                    if !self.wantsHold { self.applyHold() }
                }
            }
        } else if holding {
            holdBusy = true
            release { [weak self] _ in
                guard let self else { return }
                self.holding = false
                self.holdBusy = false
                self.restoreFocus()
                self.onFocus?(.off)
                if self.wantsHold { self.applyHold() }
            }
        } else {
            restoreFocus()
            onFocus?(.off)
        }
    }

    private func release(_ done: @escaping (Result<Data, Error>) -> Void) {
        guard let shutter, let path = shutter.manualPath else { return done(.failure(LinkError("sem comando"))) }
        request(shutter.manualMethod, path, ["af": false, "action": "release"], done)
    }

    private func useServo(_ done: @escaping (Bool) -> Void) {
        guard let path = shutter?.focusPath else { return done(false) }
        request("GET", path, nil) { [weak self] result in
            guard let self, case .success(let data) = result, let focus = CCAPIShutter.servo(in: data) else { return done(false) }
            if focus.current == focus.servo { return done(true) }
            self.request("PUT", path, ["value": focus.servo]) { changed in
                guard case .success = changed else { return done(false) }
                self.originalFocus = focus.current
                done(true)
            }
        }
    }

    private func restoreFocus() {
        guard let original = originalFocus, let path = shutter?.focusPath else { return }
        originalFocus = nil
        request("PUT", path, ["value": original]) { _ in }
    }

    func setLiveView(_ on: Bool) {
        wantsLive = on
        if on { startLive() } else { stopLive() }
    }

    private func startLive() {
        guard !liveOn, let shutter else { return }
        guard let path = shutter.livePath, let frame = shutter.framePath else {
            onNotice?("Esta câmera não manda a imagem por Wi-Fi. Use o cabo ou a imagem do iPhone.")
            return
        }
        liveOn = true
        liveToken += 1
        failures = 0
        let token = liveToken
        request("POST", path, ["liveviewsize": "medium", "cameradisplay": "on"]) { [weak self] result in
            guard let self, token == self.liveToken else { return }
            if case .success = result { return self.fetch(frame, token) }
            self.request("POST", path, ["liveviewsize": "small", "cameradisplay": "on"]) { [weak self] _ in
                self?.fetch(frame, token)
            }
        }
    }

    private func stopLive() {
        guard liveOn else { return }
        liveOn = false
        liveToken += 1
        onNotice?(nil)
        if let path = shutter?.livePath { request("POST", path, ["liveviewsize": "off", "cameradisplay": "on"]) { _ in } }
    }

    private func fetch(_ path: String, _ token: Int) {
        guard liveOn, token == liveToken else { return }
        if shooting { return later(0.03, path, token) }
        request("GET", path, nil) { [weak self] result in
            guard let self, token == self.liveToken else { return }
            if case .success(let jpeg) = result, jpeg.count > 100 {
                if self.failures > 10 { self.onNotice?(nil) }
                self.failures = 0
                self.onFrame?(jpeg, CACurrentMediaTime())
                self.later(0.005, path, token)
            } else {
                self.failures += 1
                if self.failures == 11 { self.onNotice?("A Canon não está mandando a imagem por Wi-Fi.") }
                self.later(self.failures > 10 ? 0.5 : 0.05, path, token)
            }
        }
    }

    private func later(_ wait: Double, _ path: String, _ token: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in self?.fetch(path, token) }
    }

    func disconnect() {
        // Não dá para esperar a resposta: avisa a câmera e fecha quando terminar.
        stopLive()
        if holding { release { _ in } }
        restoreFocus()
        session.finishTasksAndInvalidate()
        shutter = nil
        onState?(.off)
    }

    func shoot(hold: Double, autofocus: Bool, completion: @escaping (Result<Double, Error>) -> Void) {
        guard let shutter else { return completion(.failure(LinkError("Câmera não conectada"))) }
        guard !shooting else { return completion(.failure(LinkError("Câmera ainda disparando"))) }
        shooting = true
        let started = CFAbsoluteTimeGetCurrent()
        let end: (Result<Double, Error>) -> Void = { [weak self] result in
            self?.shooting = false
            completion(result)
            if self?.wantsHold == true || self?.holding == true { self?.applyHold() }
        }
        // Uma foto usa o comando simples; sequência segura o botão e depois solta.
        // Com o foco contínuo, o botão já está a meio curso e só a sequência completa serve.
        if let path = shutter.simplePath, !holding, hold < 0.15 || shutter.manualPath == nil {
            request("POST", path, ["af": autofocus]) { end($0.map { _ in CFAbsoluteTimeGetCurrent() - started }) }
        } else if let path = shutter.manualPath {
            request(shutter.manualMethod, path, ["af": autofocus, "action": "full_press"]) { [weak self] pressed in
                let delay = CFAbsoluteTimeGetCurrent() - started
                DispatchQueue.main.asyncAfter(deadline: .now() + max(0, hold)) {
                    guard let self else { return }
                    self.request(shutter.manualMethod, path, ["af": false, "action": "release"]) { _ in
                        self.holding = false
                        end(pressed.map { _ in delay })
                    }
                }
            }
        }
    }

    private func request(_ method: String, _ path: String, _ body: [String: Any]?,
                         _ completion: @escaping (Result<Data, Error>) -> Void) {
        guard let base, let url = URL(string: path, relativeTo: base) else {
            return completion(.failure(LinkError("Endereço inválido")))
        }
        var r = URLRequest(url: url)
        r.httpMethod = method
        if let body {
            r.httpBody = try? JSONSerialization.data(withJSONObject: body)
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        session.dataTask(with: r) { data, response, error in
            DispatchQueue.main.async {
                if let error { return completion(.failure(error)) }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard (200..<300).contains(status) else {
                    let text = status == 503 ? "câmera ocupada" : "erro \(status)"
                    return completion(.failure(LinkError(text)))
                }
                completion(.success(data ?? Data()))
            }
        }.resume()
    }
}
