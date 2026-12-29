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

struct LinkError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Um jeito de disparar a câmera (cabo ou Wi-Fi). Tudo é chamado na fila principal.
protocol CameraLink: AnyObject {
    var onState: ((LinkState) -> Void)? { get set }
    func connect()
    func disconnect()
    /// `hold`: quanto tempo segurar o botão (sequência de fotos).
    /// O resultado é o tempo, em segundos, até a câmera confirmar o disparo.
    func shoot(hold: Double, autofocus: Bool, completion: @escaping (Result<Double, Error>) -> Void)
}
