import Foundation
import DisparoCore

/// Canon EOS por Wi-Fi (CCAPI). Precisa da ativação feita uma vez no site da Canon.
final class WiFiCameraLink: CameraLink {
    var onState: ((LinkState) -> Void)?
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
            }
        }
    }

    func disconnect() {
        session.invalidateAndCancel()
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
        }
        // Uma foto usa o comando simples; sequência segura o botão e depois solta.
        if let path = shutter.simplePath, hold < 0.15 || shutter.manualPath == nil {
            request("POST", path, ["af": autofocus]) { end($0.map { _ in CFAbsoluteTimeGetCurrent() - started }) }
        } else if let path = shutter.manualPath {
            request(shutter.manualMethod, path, ["af": autofocus, "action": "full_press"]) { [weak self] pressed in
                let delay = CFAbsoluteTimeGetCurrent() - started
                DispatchQueue.main.asyncAfter(deadline: .now() + max(0, hold)) {
                    guard let self else { return }
                    self.request(shutter.manualMethod, path, ["af": false, "action": "release"]) { _ in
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
