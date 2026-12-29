import ImageIO
import UIKit
import Vision
import DisparoCore

/// Posição em que a Canon está montada. Deitada é o normal; em pé, a imagem precisa ser girada.
enum CameraPosition: String, CaseIterable {
    case landscape, gripUp, gripDown

    var vision: CGImagePropertyOrientation {
        switch self {
        case .landscape: return .up
        case .gripUp: return .left
        case .gripDown: return .right
        }
    }

    var screen: UIImage.Orientation {
        switch self {
        case .landscape: return .up
        case .gripUp: return .left
        case .gripDown: return .right
        }
    }
}

/// Recebe os quadros JPEG da Canon, abre a imagem e procura as pessoas nela.
/// Chamado sempre na fila principal; o trabalho pesado fica em outra fila.
final class CanonFeed {
    /// Imagem, pessoas encontradas nela e o instante do quadro.
    var onResult: ((UIImage, [PersonBox], Double) -> Void)?
    var position: CameraPosition = .landscape

    private let queue = DispatchQueue(label: "disparo.canon", qos: .userInteractive)
    private let request: VNDetectHumanRectanglesRequest = {
        let r = VNDetectHumanRectanglesRequest()
        r.upperBodyOnly = false
        return r
    }()
    private var busy = false
    private var pending: (Data, Double)?
    private var last: Data?
    private var token = 0

    func reset() {
        token += 1
        pending = nil
        last = nil
    }

    func push(_ jpeg: Data, at time: Double) {
        // A câmera às vezes repete o mesmo quadro; ele não traz movimento novo.
        guard jpeg != last else { return }
        last = jpeg
        guard !busy else { pending = (jpeg, time); return }
        run(jpeg, time)
    }

    private func run(_ jpeg: Data, _ time: Double) {
        busy = true
        let current = token
        let position = self.position
        queue.async { [weak self] in
            guard let self else { return }
            let found = self.analyse(jpeg, position)
            DispatchQueue.main.async {
                self.busy = false
                if current == self.token, let found { self.onResult?(found.0, found.1, time) }
                if let next = self.pending {
                    self.pending = nil
                    self.run(next.0, next.1)
                }
            }
        }
    }

    private func analyse(_ jpeg: Data, _ position: CameraPosition) -> (UIImage, [PersonBox])? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 1280,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let handler = VNImageRequestHandler(cgImage: image, orientation: position.vision, options: [:])
        try? handler.perform([request])
        let people = (request.results ?? []).people
        return (UIImage(cgImage: image, scale: 1, orientation: position.screen), people)
    }
}

extension Array where Element == VNHumanObservation {
    /// Do formato da Vision (origem embaixo) para o do app (origem em cima).
    var people: [PersonBox] {
        filter { $0.confidence > 0.45 }.map { person in
            let b = person.boundingBox
            return PersonBox(x: Double(b.minX), y: Double(1 - b.maxY),
                             width: Double(b.width), height: Double(b.height))
        }
    }
}
