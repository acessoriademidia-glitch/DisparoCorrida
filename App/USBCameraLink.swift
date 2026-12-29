import Foundation
import ImageCaptureCore
import DisparoCore

/// Canon EOS pelo cabo USB-C, com comandos PTP enviados pelo ImageCaptureCore da Apple.
final class USBCameraLink: NSObject, CameraLink {
    var onState: ((LinkState) -> Void)?

    private let browser = ICDeviceBrowser()
    private var camera: ICCameraDevice?
    private var transaction: UInt32 = 0
    private var prepared = false
    private var preparing = false
    private var shooting = false
    private var destination = CanonCaptureDestination()
    private var poll: Timer?
    private var ticks = 0

    func connect() {
        onState?(.working("Pedindo permissão…"))
        browser.delegate = self
        browser.requestControlAuthorization { [weak self] status in
            DispatchQueue.main.async {
                guard let self else { return }
                guard status == .authorized else {
                    self.onState?(.failed("Sem permissão. Libere em Ajustes > Disparo Corrida."))
                    return
                }
                self.onState?(.working("Ligue a câmera e conecte o cabo"))
                self.browser.start()
            }
        }
    }

    func disconnect() {
        poll?.invalidate()
        poll = nil
        if prepared {
            send(PTPOp.setRemoteMode, [0]) { _ in }
        }
        camera?.requestCloseSession()
        camera = nil
        prepared = false
        preparing = false
        shooting = false
        browser.stop()
        onState?(.off)
    }

    func shoot(hold: Double, autofocus: Bool, completion: @escaping (Result<Double, Error>) -> Void) {
        guard prepared else { return completion(.failure(LinkError("Câmera não conectada"))) }
        guard !shooting else { return completion(.failure(LinkError("Câmera ainda disparando"))) }
        shooting = true
        // Segundo parâmetro: 0 = usa o foco da câmera, 1 = dispara sem focar.
        let focus: UInt32 = autofocus ? 0 : 1
        let started = CFAbsoluteTimeGetCurrent()
        send(PTPOp.remoteReleaseOn, [1, focus]) { [weak self] half in
            guard let self else { return }
            if case .failure(let error) = half { return self.finish(.failure(error), completion) }
            self.send(PTPOp.remoteReleaseOn, [2, focus]) { full in
                let delay = CFAbsoluteTimeGetCurrent() - started
                DispatchQueue.main.asyncAfter(deadline: .now() + max(0, hold)) {
                    // Solta sempre, mesmo se o disparo falhou.
                    self.send(PTPOp.remoteReleaseOff, [2]) { _ in
                        self.finish(full.map { _ in delay }, completion)
                    }
                }
            }
        }
    }

    private func finish(_ result: Result<Double, Error>, _ completion: @escaping (Result<Double, Error>) -> Void) {
        send(PTPOp.remoteReleaseOff, [1]) { [weak self] _ in
            completion(result)
            guard let self else { return }
            // A câmera fica "ocupada" se os avisos dela não forem lidos.
            self.readEvents { self.shooting = false }
        }
    }

    // MARK: Preparação

    private func prepare() {
        guard !prepared, !preparing, let camera else { return }
        preparing = true
        let name = camera.name ?? "Câmera"
        onState?(.working("Preparando \(name)…"))
        send(PTPOp.setRemoteMode, [1]) { [weak self] result in
            guard let self else { return }
            if case .failure(let error) = result {
                self.preparing = false
                self.onState?(.failed("\(name) não aceitou o controle: \(error.localizedDescription)"))
                return
            }
            self.send(PTPOp.setEventMode, [1]) { _ in
                self.readEvents {
                    self.fixDestination {
                        self.preparing = false
                        self.prepared = true
                        self.onState?(.ready("\(name) · cabo"))
                        self.startPolling()
                    }
                }
            }
        }
    }

    private func fixDestination(_ done: @escaping () -> Void) {
        guard let value = destination.cardFix else { return done() }
        let payload = PTPCodec.propertyPayload(CanonCaptureDestination.property, value: value)
        send(PTPOp.setPropValueEx, [], out: payload) { _ in done() }
    }

    private func startPolling() {
        poll?.invalidate()
        poll = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, self.prepared, !self.shooting else { return }
            self.ticks += 1
            self.readEvents {}
            if self.ticks % 20 == 0 { self.send(PTPOp.keepDeviceOn, []) { _ in } }
        }
    }

    private func readEvents(_ done: @escaping () -> Void) {
        send(PTPOp.getEvent, []) { [weak self] result in
            if case .success(let data) = result { self?.destination.apply(eventData: data) }
            done()
        }
    }

    // MARK: PTP

    private func send(_ code: UInt16, _ params: [UInt32], out: Data? = nil,
                      completion: @escaping (Result<Data, Error>) -> Void) {
        guard let camera else { return completion(.failure(LinkError("Cabo desconectado"))) }
        transaction &+= 1
        let command = PTPCodec.command(code, transaction: transaction, params: params)
        camera.requestSendPTPCommand(command, outData: out) { first, second, error in
            DispatchQueue.main.async {
                if let error { return completion(.failure(error)) }
                // Um dos blocos é a resposta (tipo 3) e o outro são os dados.
                if let response = PTPCodec.response(in: second) {
                    completion(response.isOK ? .success(first) : .failure(LinkError(response.explanation)))
                } else if let response = PTPCodec.response(in: first) {
                    completion(response.isOK ? .success(second) : .failure(LinkError(response.explanation)))
                } else {
                    completion(.failure(LinkError("resposta desconhecida da câmera")))
                }
            }
        }
    }
}

extension USBCameraLink: ICDeviceBrowserDelegate {
    func deviceBrowser(_ browser: ICDeviceBrowser, didAdd device: ICDevice, moreComing: Bool) {
        DispatchQueue.main.async {
            guard self.camera == nil, let found = device as? ICCameraDevice else { return }
            self.camera = found
            found.delegate = self
            self.onState?(.working("Abrindo \(found.name ?? "câmera")…"))
            found.requestOpenSession()
        }
    }

    func deviceBrowser(_ browser: ICDeviceBrowser, didRemove device: ICDevice, moreGoing: Bool) {
        DispatchQueue.main.async { self.lost(device) }
    }

    private func lost(_ device: ICDevice) {
        guard let camera, camera === device else { return }
        poll?.invalidate()
        poll = nil
        self.camera = nil
        prepared = false
        preparing = false
        shooting = false
        onState?(.working("Cabo solto ou câmera desligada"))
    }
}

extension USBCameraLink: ICCameraDeviceDelegate {
    func device(_ device: ICDevice, didOpenSessionWithError error: Error?) {
        DispatchQueue.main.async {
            if let error {
                self.onState?(.failed("Não abriu a câmera: \(error.localizedDescription)"))
            } else {
                self.prepare()
            }
        }
    }

    func deviceDidBecomeReady(withCompleteContentCatalog device: ICCameraDevice) {
        // O iOS terminou de ler o cartão. Tenta de novo se a primeira tentativa falhou.
        DispatchQueue.main.async { self.prepare() }
    }

    func didRemove(_ device: ICDevice) {
        DispatchQueue.main.async { self.lost(device) }
    }

    func device(_ device: ICDevice, didCloseSessionWithError error: Error?) {}
    func cameraDevice(_ camera: ICCameraDevice, didAdd items: [ICCameraItem]) {}
    func cameraDevice(_ camera: ICCameraDevice, didRemove items: [ICCameraItem]) {}
    func cameraDevice(_ camera: ICCameraDevice, didReceiveThumbnail thumbnail: CGImage?, for item: ICCameraItem, error: Error?) {}
    func cameraDevice(_ camera: ICCameraDevice, didReceiveMetadata metadata: [AnyHashable: Any]?, for item: ICCameraItem, error: Error?) {}
    func cameraDevice(_ camera: ICCameraDevice, didRenameItems items: [ICCameraItem]) {}
    func cameraDeviceDidChangeCapability(_ camera: ICCameraDevice) {}
    func cameraDevice(_ camera: ICCameraDevice, didReceivePTPEvent eventData: Data) {}
    func cameraDeviceDidRemoveAccessRestriction(_ device: ICDevice) {}
    func cameraDeviceDidEnableAccessRestriction(_ device: ICDevice) {}
}
