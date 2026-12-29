import AVFoundation
import Vision
import DisparoCore

/// Câmera do iPhone + reconhecimento de pessoas (Vision, tudo dentro do aparelho).
final class VisionCamera: NSObject {
    let session = AVCaptureSession()
    /// Pessoas encontradas e o instante do quadro. Chamado na fila principal.
    var onPeople: (([PersonBox], Double) -> Void)?
    var onProblem: ((String) -> Void)?

    private let queue = DispatchQueue(label: "disparo.camera", qos: .userInteractive)
    private let output = AVCaptureVideoDataOutput()
    private var device: AVCaptureDevice?
    private var wideFactor: CGFloat = 1
    private var configured = false
    private var wantedZoom = 1.0
    private var coordinator: AVCaptureDevice.RotationCoordinator?
    private var observers: [NSKeyValueObservation] = []
    private weak var preview: AVCaptureVideoPreviewLayer?
    private let request: VNDetectHumanRectanglesRequest = {
        let r = VNDetectHumanRectanglesRequest()
        r.upperBodyOnly = false
        return r
    }()

    func start() {
        AVCaptureDevice.requestAccess(for: .video) { [weak self] allowed in
            guard let self else { return }
            guard allowed else {
                DispatchQueue.main.async { self.onProblem?("Libere a câmera em Ajustes > Disparo Corrida.") }
                return
            }
            self.queue.async {
                self.configure()
                if self.configured, !self.session.isRunning { self.session.startRunning() }
                DispatchQueue.main.async { self.followRotation() }
            }
        }
    }

    func stop() {
        queue.async { if self.session.isRunning { self.session.stopRunning() } }
    }

    func attach(_ layer: AVCaptureVideoPreviewLayer) {
        preview = layer
        layer.session = session
        layer.videoGravity = .resizeAspect
        followRotation()
    }

    /// 1 = lente principal; 0,5 = ultra-angular.
    func setZoom(_ value: Double) {
        queue.async {
            self.wantedZoom = value
            guard let device = self.device else { return }
            let factor = min(max(CGFloat(value) * self.wideFactor, device.minAvailableVideoZoomFactor),
                             device.maxAvailableVideoZoomFactor)
            if (try? device.lockForConfiguration()) != nil {
                device.videoZoomFactor = factor
                device.unlockForConfiguration()
            }
        }
    }

    private func configure() {
        guard !configured else { return }
        let candidate = AVCaptureDevice.default(.builtInTripleCamera, for: .video, position: .back)
            ?? AVCaptureDevice.default(.builtInDualWideCamera, for: .video, position: .back)
            ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        guard let found = candidate, let input = try? AVCaptureDeviceInput(device: found) else {
            DispatchQueue.main.async { self.onProblem?("Não consegui abrir a câmera do iPhone.") }
            return
        }
        session.beginConfiguration()
        session.sessionPreset = .hd1280x720
        if session.canAddInput(input) { session.addInput(input) }
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(output) { session.addOutput(output) }
        session.commitConfiguration()
        device = found
        if found.deviceType != .builtInWideAngleCamera, let first = found.virtualDeviceSwitchOverVideoZoomFactors.first {
            wideFactor = CGFloat(truncating: first)
        }
        configured = true
        setZoom(wantedZoom)
    }

    /// Mantém imagem e detecção em pé nos dois lados da posição deitada.
    private func followRotation() {
        guard coordinator == nil, let device, let preview else { return }
        let c = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: preview)
        coordinator = c
        let apply: () -> Void = { [weak self] in
            guard let self, let c = self.coordinator else { return }
            let onScreen = c.videoRotationAngleForHorizonLevelPreview
            if let link = self.preview?.connection, link.isVideoRotationAngleSupported(onScreen) {
                link.videoRotationAngle = onScreen
            }
            // Usa o mesmo ângulo da tela, para os quadrados baterem com a imagem.
            self.queue.async {
                if let link = self.output.connection(with: .video), link.isVideoRotationAngleSupported(onScreen) {
                    link.videoRotationAngle = onScreen
                }
            }
        }
        observers = [c.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.new]) { _, _ in
            DispatchQueue.main.async { apply() }
        }]
        apply()
    }
}

extension VisionCamera: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let time = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
        let handler = VNImageRequestHandler(cvPixelBuffer: pixels, orientation: .up, options: [:])
        do { try handler.perform([request]) } catch { return }
        let people = (request.results ?? [])
            .filter { $0.confidence > 0.45 }
            .map { person -> PersonBox in
                let b = person.boundingBox // origem embaixo à esquerda
                return PersonBox(x: Double(b.minX), y: Double(1 - b.maxY),
                                 width: Double(b.width), height: Double(b.height))
            }
        DispatchQueue.main.async { self.onPeople?(people, time) }
    }
}
