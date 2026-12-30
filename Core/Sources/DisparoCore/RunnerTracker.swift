import Foundation

/// Caixa de uma pessoa, normalizada de 0 a 1, com a origem no canto superior esquerdo.
public struct PersonBox: Equatable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
    public var centerX: Double { x + width / 2 }
    public var centerY: Double { y + height / 2 }
}

public enum TriggerMode: String, CaseIterable {
    case line       // cruza a linha, passando de lado
    case approach   // vem de frente e chega ao tamanho escolhido
}

public enum TriggerDirection: String, CaseIterable {
    case both, leftToRight, rightToLeft
}

public struct TriggerSettings: Equatable {
    public var mode: TriggerMode = .line
    public var direction: TriggerDirection = .both
    public var lineX: Double = 0.5
    /// Altura da pessoa na tela (0 a 1) que dispara no modo "de frente".
    public var targetHeight: Double = 0.6
    /// Quanto antes mandar o disparo, em segundos, para compensar o atraso.
    public var lead: Double = 0.12
    /// Pessoas menores que isso (fundo, público distante) são ignoradas.
    public var minHeight: Double = 0.12
    /// Tempo mínimo entre dois disparos.
    public var cooldown: Double = 0.35
    public init() {}
}

public struct Track: Equatable {
    public let id: Int
    public var box: PersonBox
    public var vx: Double = 0
    public var vy: Double = 0
    public var vh: Double = 0
    public var lastSeen: Double
    public var hits: Int = 1
    public var fired = false
    public let firstBox: PersonBox
}

public struct FrameResult: Equatable {
    /// Quantas pessoas novas passaram neste quadro.
    public var crossed: Int = 0
    /// Verdadeiro quando a câmera deve disparar agora.
    public var shouldShoot = false
}

/// Acompanha cada corredor entre os quadros e decide a hora do disparo.
/// Cada pessoa dispara uma única vez.
public final class RunnerTracker {
    public private(set) var tracks: [Track] = []
    public private(set) var total = 0
    public var settings = TriggerSettings()
    private var nextID = 1
    private var lastShot = -Double.infinity
    /// Tempo que uma pessoa pode sumir (a imagem para enquanto a câmera fotografa) sem virar outra.
    public var maxGap = 0.5
    /// Largura dividida pela altura da imagem.
    public var aspect = 16.0 / 9.0

    public init() {}

    public func resetCount() { total = 0 }

    public func resetTracks() { tracks = [] }

    @discardableResult
    public func update(_ boxes: [PersonBox], at time: Double) -> FrameResult {
        let people = boxes.filter { $0.height >= settings.minHeight }
        tracks.removeAll { time - $0.lastSeen > maxGap }
        associate(people, at: time)

        var result = FrameResult()
        for i in tracks.indices where tracks[i].lastSeen == time && !tracks[i].fired {
            if shouldFire(tracks[i]) {
                tracks[i].fired = true
                total += 1
                result.crossed += 1
            }
        }
        if result.crossed > 0, time - lastShot >= settings.cooldown {
            lastShot = time
            result.shouldShoot = true
        }
        return result
    }

    private func associate(_ people: [PersonBox], at time: Double) {
        var pairs: [(cost: Double, track: Int, person: Int)] = []
        for (t, track) in tracks.enumerated() {
            let dt = time - track.lastSeen
            let px = track.box.centerX + track.vx * dt
            let py = track.box.centerY + track.vy * dt
            for (p, box) in people.enumerated() {
                let size = max(track.box.height, box.height)
                let ratio = min(track.box.height, box.height) / size
                // Distância medida em alturas de pessoa; o formato da imagem corrige a escala horizontal.
                let dx = (box.centerX - px) * aspect
                let dy = box.centerY - py
                let distance = (dx * dx + dy * dy).squareRoot() / size
                if distance < 0.6, ratio > 0.55 {
                    pairs.append((distance + (1 - ratio) * 0.5, t, p))
                }
            }
        }
        pairs.sort { $0.cost < $1.cost }
        var usedTracks = Set<Int>()
        var usedPeople = Set<Int>()
        for pair in pairs where !usedTracks.contains(pair.track) && !usedPeople.contains(pair.person) {
            usedTracks.insert(pair.track)
            usedPeople.insert(pair.person)
            move(pair.track, to: people[pair.person], at: time)
        }
        for (p, box) in people.enumerated() where !usedPeople.contains(p) {
            tracks.append(Track(id: nextID, box: box, lastSeen: time, firstBox: box))
            nextID += 1
        }
    }

    private func move(_ index: Int, to box: PersonBox, at time: Double) {
        var track = tracks[index]
        let dt = max(time - track.lastSeen, 0.001)
        let a = track.hits == 1 ? 1.0 : 0.35
        track.vx += a * ((box.centerX - track.box.centerX) / dt - track.vx)
        track.vy += a * ((box.centerY - track.box.centerY) / dt - track.vy)
        track.vh += a * ((box.height - track.box.height) / dt - track.vh)
        track.box = box
        track.lastSeen = time
        track.hits += 1
        tracks[index] = track
    }

    /// Segundos até a pessoa chegar ao ponto da foto, ou nil se ela não está indo para lá.
    public func timeToPhoto(_ track: Track) -> Double? {
        guard track.hits >= 3, !track.fired else { return nil }
        let left: Double
        switch settings.mode {
        case .line:
            guard abs(track.vx) > 0.03 else { return nil }
            if settings.direction == .leftToRight && track.vx < 0 { return nil }
            if settings.direction == .rightToLeft && track.vx > 0 { return nil }
            left = (settings.lineX - track.box.centerX) / track.vx
        case .approach:
            guard track.vh > 0.01 else { return nil }
            left = (settings.targetHeight - track.box.height) / track.vh
        }
        return left > 0 && left <= 5 ? left : nil
    }

    private func shouldFire(_ track: Track) -> Bool {
        guard track.hits >= 3 else { return false }
        switch settings.mode {
        case .line:
            let travelled = track.box.centerX - track.firstBox.centerX
            // Quem está parado perto da linha não pode disparar.
            guard abs(travelled) > track.box.width * 0.45, abs(track.vx) > 0.03 else { return false }
            let goingRight = travelled > 0
            guard goingRight == (track.vx > 0) else { return false }
            if settings.direction == .leftToRight && !goingRight { return false }
            if settings.direction == .rightToLeft && goingRight { return false }
            let predicted = track.box.centerX + track.vx * settings.lead
            return goingRight
                ? track.firstBox.centerX < settings.lineX && predicted >= settings.lineX
                : track.firstBox.centerX > settings.lineX && predicted <= settings.lineX
        case .approach:
            let grown = track.box.height - track.firstBox.height
            guard grown > 0.03, track.vh > 0.01 else { return false }
            return track.firstBox.height < settings.targetHeight
                && track.box.height + track.vh * settings.lead >= settings.targetHeight
        }
    }
}
