import Foundation

enum LinkState: Equatable {
    case off
    case working(String)
    case ready(String)
    case failed(String)

    var text: String {
        switch self {
        case .off: return "Desconectada"
        case .working(let t), .ready(let t), .failed(let t): return t
        }
    }

    var isReady: Bool {
        if case .ready = self { return true }
        return false
    }
}

/// Situação do foco contínuo na Canon.
enum FocusState: Equatable {
    case off
    case following    // a câmera segue focando
    case needsServo   // a câmera não aceitou o Servo; foca só na hora da foto
    case manual       // lente ou câmera em foco manual
    case unavailable  // não deu para manter o foco ligado
}

struct LinkError: LocalizedError {
    let message: String
    /// Falha passageira: a câmera só pediu para esperar.
    let temporary: Bool
    init(_ message: String, temporary: Bool = false) { self.message = message; self.temporary = temporary }
    var errorDescription: String? { message }
}

/// Um jeito de disparar a câmera (cabo ou Wi-Fi). Tudo é chamado na fila principal.
protocol CameraLink: AnyObject {
    var onState: ((LinkState) -> Void)? { get set }
    /// Um quadro JPEG da imagem ao vivo da câmera e o instante em que chegou.
    var onFrame: ((Data, Double) -> Void)? { get set }
    /// Aviso sobre a imagem ao vivo; nil quando ela volta.
    var onNotice: ((String?) -> Void)? { get set }
    /// Situação do foco contínuo.
    var onFocus: ((FocusState) -> Void)? { get set }
    func connect()
    func disconnect()
    /// Liga ou desliga a imagem ao vivo. Pode ser chamado antes de a câmera estar pronta.
    func setLiveView(_ on: Bool)
    /// Mantém a câmera focando sem parar. Pode ser chamado antes de a câmera estar pronta.
    func setFocusHold(_ on: Bool)
    /// `hold`: quanto tempo segurar o botão (sequência de fotos).
    /// O resultado é o tempo, em segundos, até a câmera confirmar o disparo.
    func shoot(hold: Double, autofocus: Bool, completion: @escaping (Result<Double, Error>) -> Void)
}
