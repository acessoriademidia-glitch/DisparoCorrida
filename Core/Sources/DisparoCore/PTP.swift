import Foundation

/// Códigos PTP usados para disparar uma Canon EOS pelo cabo USB.
/// Valores públicos, os mesmos usados por libgphoto2 e Open EOS Control.
public enum PTPOp {
    public static let setPropValueEx: UInt16 = 0x9110
    public static let setRemoteMode: UInt16 = 0x9114
    public static let setEventMode: UInt16 = 0x9115
    public static let getEvent: UInt16 = 0x9116
    public static let keepDeviceOn: UInt16 = 0x911D
    public static let remoteReleaseOn: UInt16 = 0x9128
    public static let remoteReleaseOff: UInt16 = 0x9129
    public static let getViewFinderData: UInt16 = 0x9153
}

public struct PTPResponse: Equatable {
    public static let ok: UInt16 = 0x2001
    public static let busy: UInt16 = 0x2019
    /// A câmera ainda não tem um quadro novo da imagem ao vivo.
    public static let notReady: UInt16 = 0xA102
    public let code: UInt16
    public init(code: UInt16) { self.code = code }
    public var isOK: Bool { code == PTPResponse.ok }
    /// Vale a pena tentar de novo daqui a pouco.
    public var isTemporary: Bool { code == PTPResponse.busy || code == PTPResponse.notReady }

    public var explanation: String {
        switch code {
        case 0x2001: return "OK"
        case 0x2002: return "erro geral da câmera"
        case 0x2003: return "sessão fechada"
        case 0x2005: return "comando não aceito por esta câmera"
        case 0x2019: return "câmera ocupada"
        case 0xA102: return "imagem ainda não pronta"
        default: return String(format: "código 0x%04X", Int(code))
        }
    }
}

public enum PTPCodec {
    /// Pacote de comando: tamanho(4) tipo=1(2) código(2) transação(4) parâmetros(4 cada), little-endian.
    public static func command(_ code: UInt16, transaction: UInt32, params: [UInt32] = []) -> Data {
        var d = Data()
        append32(&d, UInt32(12 + params.count * 4))
        append16(&d, 1)
        append16(&d, code)
        append32(&d, transaction)
        for p in params { append32(&d, p) }
        return d
    }

    /// Dados de SetDevicePropValueEx: tamanho, propriedade, valor.
    public static func propertyPayload(_ property: UInt32, value: UInt32) -> Data {
        var d = Data()
        append32(&d, 12)
        append32(&d, property)
        append32(&d, value)
        return d
    }

    /// Procura o pacote de resposta (tipo 3) num bloco devolvido pelo iOS.
    public static func response(in data: Data) -> PTPResponse? {
        // A resposta é curta. Um bloco grande é sempre dado, mesmo que comece parecido.
        guard data.count >= 8, data.count <= 64 else { return nil }
        let b = [UInt8](data)
        guard read16(b, 4) == 3 else { return nil }
        return PTPResponse(code: read16(b, 6))
    }

    public static func read16(_ b: [UInt8], _ i: Int) -> UInt16 {
        UInt16(b[i]) | (UInt16(b[i + 1]) << 8)
    }

    public static func read32(_ b: [UInt8], _ i: Int) -> UInt32 {
        UInt32(b[i]) | (UInt32(b[i + 1]) << 8) | (UInt32(b[i + 2]) << 16) | (UInt32(b[i + 3]) << 24)
    }

    static func append16(_ d: inout Data, _ v: UInt16) {
        d.append(UInt8(v & 0xFF))
        d.append(UInt8(v >> 8))
    }

    static func append32(_ d: inout Data, _ v: UInt32) {
        for s in [0, 8, 16, 24] { d.append(UInt8((v >> UInt32(s)) & 0xFF)) }
    }
}

/// Onde a câmera grava a foto. O app só mexe nisso se ela estiver mandando para o computador.
public struct CanonCaptureDestination: Equatable {
    public static let property: UInt32 = 0xD11C
    public static let host: UInt32 = 4
    public var current: UInt32?
    public var available: [UInt32] = []
    public init() {}

    /// Valor a gravar para as fotos irem ao cartão, ou nil se já está certo ou se não há como saber.
    public var cardFix: UInt32? {
        guard current == CanonCaptureDestination.host else { return nil }
        return available.first { $0 != CanonCaptureDestination.host }
    }

    /// Lê os blocos de GetEvent. Aceita dados com ou sem o cabeçalho PTP de 12 bytes.
    public mutating func apply(eventData: Data) {
        var b = [UInt8](eventData)
        if b.count >= 12, PTPCodec.read16(b, 4) == 2, PTPCodec.read16(b, 6) == PTPOp.getEvent {
            b.removeFirst(12)
        }
        var i = 0
        while i + 8 <= b.count {
            let size = Int(PTPCodec.read32(b, i))
            let type = PTPCodec.read32(b, i + 4)
            guard size >= 8, i + size <= b.count else { return }
            if type == 0xC189, size >= 16, PTPCodec.read32(b, i + 8) == CanonCaptureDestination.property {
                current = PTPCodec.read32(b, i + 12)
            } else if type == 0xC18A, size >= 20, PTPCodec.read32(b, i + 8) == CanonCaptureDestination.property {
                let count = Int(PTPCodec.read32(b, i + 16))
                if count <= 64, 20 + count * 4 <= size {
                    available = (0..<count).map { PTPCodec.read32(b, i + 20 + $0 * 4) }
                }
            }
            i += size
        }
    }
}

/// Imagem ao vivo da câmera (a mesma que aparece na tela dela), pedida quadro a quadro.
public enum CanonLiveView {
    public static let modeProperty: UInt32 = 0xD1B1
    public static let outputProperty: UInt32 = 0xD1B0
    /// Bits do destino da imagem: 1 = tela da câmera, 2 = cabo.
    public static let screen: UInt32 = 1
    public static let cable: UInt32 = 2
    public static let requestParams: [UInt32] = [0x0020_0000, 0, 0]

    /// Tira o JPEG da resposta: blocos de tamanho(4) tipo(4) dados. O JPEG vem no tipo 1, 9 ou 11.
    public static func jpeg(in data: Data) -> Data? {
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Data? in
            func u16(_ i: Int) -> Int { Int(raw[i]) | Int(raw[i + 1]) << 8 }
            func u32(_ i: Int) -> Int { u16(i) | u16(i + 2) << 16 }
            var i = 0
            // Aceita dados com ou sem o cabeçalho PTP de 12 bytes.
            if raw.count >= 12, u16(4) == 2, u16(6) == Int(PTPOp.getViewFinderData) { i = 12 }
            while i + 8 <= raw.count {
                let size = u32(i)
                let type = u32(i + 4)
                guard size >= 8, size <= raw.count - i else { return nil }
                if type == 1 || type == 9 || type == 11, size > 12, raw[i + 8] == 0xFF, raw[i + 9] == 0xD8 {
                    return Data(raw[(i + 8)..<(i + size)])
                }
                i += size
            }
            return nil
        }
    }

    /// Último valor do destino da imagem nos avisos da câmera (GetEvent), se houver.
    public static func output(in eventData: Data) -> UInt32? {
        CanonEvents.value(of: outputProperty, in: eventData)
    }
}

/// Leitura dos avisos da câmera: blocos de tamanho(4) tipo(4) dados.
public enum CanonEvents {
    /// Último valor avisado de uma propriedade de 32 bits, se houver.
    public static func value(of property: UInt32, in eventData: Data) -> UInt32? {
        var b = [UInt8](eventData)
        if b.count >= 12, PTPCodec.read16(b, 4) == 2, PTPCodec.read16(b, 6) == PTPOp.getEvent {
            b.removeFirst(12)
        }
        var i = 0
        var value: UInt32?
        while i + 8 <= b.count {
            let size = Int(PTPCodec.read32(b, i))
            guard size >= 8, i + size <= b.count else { break }
            if PTPCodec.read32(b, i + 4) == 0xC189, size >= 16, PTPCodec.read32(b, i + 8) == property {
                value = PTPCodec.read32(b, i + 12)
            }
            i += size
        }
        return value
    }
}

/// Modo de foco da Canon. Só o Servo segue focando enquanto o botão fica a meio curso.
public enum CanonFocus {
    public static let property: UInt32 = 0xD108
    public static let oneShot: UInt32 = 0
    public static let servo: UInt32 = 1
    public static let automatic: UInt32 = 2
    public static let manual: UInt32 = 3
}
