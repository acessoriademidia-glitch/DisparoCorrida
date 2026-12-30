import Foundation

/// Comando de disparo por Wi-Fi (Canon CCAPI), descoberto na própria câmera.
public struct CCAPIShutter: Equatable {
    public var simplePath: String?
    public var manualPath: String?
    public var manualMethod = "POST"
    /// Imagem ao vivo: ligar/desligar e pegar um quadro.
    public var livePath: String?
    public var framePath: String?
    /// Operação de foco (One-Shot, Servo).
    public var focusPath: String?

    /// Lê a lista de comandos que a câmera devolve em GET /ccapi.
    public init(discovery data: Data) {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        // Versões mais novas por último, para prevalecerem.
        for version in root.keys.sorted() {
            guard let entries = root[version] as? [[String: Any]] else { continue }
            for entry in entries {
                var path = ""
                if let full = entry["url"] as? String {
                    path = URL(string: full)?.path ?? ""
                } else if let relative = entry["path"] as? String {
                    path = relative.hasPrefix("/ccapi") ? relative : "/ccapi/\(version)\(relative)"
                }
                if path.hasSuffix("/shooting/control/shutterbutton"), entry["post"] as? Bool == true {
                    simplePath = path
                }
                if path.hasSuffix("/shooting/liveview"), entry["post"] as? Bool == true { livePath = path }
                if path.hasSuffix("/shooting/liveview/flip"), entry["get"] as? Bool == true { framePath = path }
                if path.hasSuffix("/shooting/settings/afoperation"), entry["put"] as? Bool == true { focusPath = path }
                if path.hasSuffix("/shooting/control/shutterbutton/manual") {
                    if entry["put"] as? Bool == true {
                        manualPath = path; manualMethod = "PUT"
                    } else if entry["post"] as? Bool == true {
                        manualPath = path; manualMethod = "POST"
                    }
                }
            }
        }
    }

    /// Resposta de GET no modo de foco: o valor atual e o nome que esta câmera dá ao Servo.
    public static func servo(in data: Data) -> (current: String, servo: String)? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let current = root["value"] as? String,
              let options = root["ability"] as? [String],
              let servo = options.first(where: { $0.lowercased().contains("servo") }) else { return nil }
        return (current, servo)
    }

    /// Aceita "192.168.1.2", "192.168.1.2:8080" ou o endereço completo.
    public static func baseURL(from text: String) -> URL? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return nil }
        if !t.contains("://") { t = "http://" + t }
        guard var c = URLComponents(string: t), let host = c.host, !host.isEmpty else { return nil }
        if c.port == nil && c.scheme == "http" { c.port = 8080 }
        c.path = ""
        c.query = nil
        return c.url
    }
}
