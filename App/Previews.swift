import AVFoundation
import QuartzCore
import SwiftUI
import UIKit

struct CameraPreview: UIViewRepresentable {
    let camera: VisionCamera

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.backgroundColor = .black
        camera.attach(view.previewLayer)
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}
}

/// Guarda a tela onde os quadros da Canon aparecem, sem redesenhar o resto do app a cada quadro.
final class CanonScreen {
    private(set) var image: UIImage?
    weak var view: UIImageView? { didSet { view?.image = image } }
    /// Cópia desfocada que preenche o resto da tela. Muda devagar, então não precisa de todos os quadros.
    weak var backdrop: UIImageView? { didSet { backdrop?.image = image } }
    private var backdropTime = 0.0

    func show(_ new: UIImage?) {
        image = new
        view?.image = new
        let now = CACurrentMediaTime()
        if new == nil || now - backdropTime > 0.4 {
            backdropTime = now
            backdrop?.image = new
        }
    }
}

struct CanonPreview: UIViewRepresentable {
    let screen: CanonScreen

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.backgroundColor = .clear
        view.contentMode = .scaleAspectFit
        // Sem isto, a imagem empurraria o tamanho da tela.
        for axis in [NSLayoutConstraint.Axis.horizontal, .vertical] {
            view.setContentHuggingPriority(.fittingSizeLevel, for: axis)
            view.setContentCompressionResistancePriority(.fittingSizeLevel, for: axis)
        }
        screen.view = view
        return view
    }

    func updateUIView(_ uiView: UIImageView, context: Context) {}

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIImageView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}

/// A imagem da Canon desfocada, atrás de tudo. É só acabamento: a foto de verdade fica no meio, inteira.
struct CanonBackdrop: UIViewRepresentable {
    let screen: CanonScreen

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.backgroundColor = .black
        view.contentMode = .scaleAspectFill
        view.clipsToBounds = true
        let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterialDark))
        blur.frame = view.bounds
        blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(blur)
        for axis in [NSLayoutConstraint.Axis.horizontal, .vertical] {
            view.setContentHuggingPriority(.fittingSizeLevel, for: axis)
            view.setContentCompressionResistancePriority(.fittingSizeLevel, for: axis)
        }
        screen.backdrop = view
        return view
    }

    func updateUIView(_ uiView: UIImageView, context: Context) {}

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIImageView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}
