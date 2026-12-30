import SwiftUI
import DisparoCore

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    @State private var showSettings = false

    private let dockWidth: CGFloat = 104

    var body: some View {
        GeometryReader { geo in
            let safe = geo.safeAreaInsets
            let full = CGSize(width: geo.size.width + safe.leading + safe.trailing,
                              height: geo.size.height + safe.top + safe.bottom)
            let tall = full.height > full.width
            let pad = margins(safe, tall: tall)
            let picture = pictureFrame(full, pad, tall: tall)
            ZStack(alignment: .topLeading) {
                Color.black
                if model.source == .canon {
                    CanonBackdrop(screen: model.canonScreen)
                        .frame(width: full.width, height: full.height)
                }
                LiveView()
                    .frame(width: picture.width, height: picture.height)
                    .offset(x: picture.minX, y: picture.minY)
                controls(tall: tall)
                    .padding(pad)
                    .frame(width: full.width, height: full.height)
                if model.flash { edge }
            }
            .frame(width: full.width, height: full.height, alignment: .topLeading)
            .offset(x: -safe.leading, y: -safe.top)
        }
        .background(Color.black.ignoresSafeArea())
        .ignoresSafeArea(.keyboard)
        .dynamicTypeSize(.xSmall ... .xLarge)
        .sheet(isPresented: $showSettings) { SettingsView().environmentObject(model) }
    }

    // MARK: Medidas

    private func margins(_ safe: EdgeInsets, tall: Bool) -> EdgeInsets {
        tall
            ? EdgeInsets(top: max(safe.top, 12) + 4, leading: 14, bottom: max(safe.bottom, 14), trailing: 14)
            : EdgeInsets(top: max(safe.top, 16), leading: max(safe.leading, 14) + 6,
                         bottom: max(safe.bottom, 16), trailing: max(safe.trailing, 14))
    }

    /// A imagem fica sempre inteira e do maior tamanho que couber ao lado (ou acima) dos botões.
    private func pictureFrame(_ full: CGSize, _ pad: EdgeInsets, tall: Bool) -> CGRect {
        let shape = CGFloat(max(model.aspect, 0.1))
        if tall {
            let top = pad.top + 54
            let room = CGSize(width: full.width, height: max(full.height - top - pad.bottom - dockWidth - 10, 100))
            let width = min(room.width, room.height * shape)
            let height = width / shape
            return CGRect(x: (full.width - width) / 2, y: top + (room.height - height) / 2, width: width, height: height)
        }
        let room = CGSize(width: max(full.width - pad.trailing - dockWidth, 100), height: full.height)
        let width = min(room.width, room.height * shape)
        let height = width / shape
        return CGRect(x: max(min((full.width - width) / 2, room.width - width), 0), y: (full.height - height) / 2,
                      width: width, height: height)
    }

    // MARK: Botões

    @ViewBuilder
    private func controls(tall: Bool) -> some View {
        if tall {
            VStack(spacing: 12) {
                overlays
                HStack(spacing: 0) { dockItems }
                    .padding(.horizontal, 22)
                    .frame(maxWidth: 420)
                    .frame(height: dockWidth)
                    .glass(Capsule(), sun: model.sun)
            }
        } else {
            HStack(spacing: 12) {
                overlays
                VStack(spacing: 0) { dockItems }
                    .padding(.vertical, 14)
                    .frame(maxHeight: 360)
                    .frame(width: dockWidth)
                    .glass(Capsule(), sun: model.sun)
            }
        }
    }

    private var overlays: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                status
                Spacer(minLength: 0)
                modes
            }
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 8) {
                    focusChip
                    if let text = model.message ?? model.notice { warning(text) }
                }
                Spacer(minLength: 0)
                if let card = model.card { shotCard(card) }
            }
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 8) {
                counter
                Spacer(minLength: 0)
                if model.source == .canon, model.linkState.isReady { turnButton }
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.card)
    }

    /// Mostra a ligação; tocar conecta ou cancela.
    private var status: some View {
        Button {
            isWorking ? model.disconnect() : model.connect()
        } label: {
            HStack(spacing: 9) {
                Circle().fill(statusColor).frame(width: 9, height: 9)
                Text(statusText).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
            }
            .padding(.horizontal, 16)
            .frame(height: 44)
            .glass(Capsule(), sun: model.sun)
        }
        .buttonStyle(PressStyle())
        .disabled(model.linkState.isReady)
        .accessibilityLabel("Canon: \(model.linkState.text)")
    }

    private var statusText: String {
        switch model.linkState {
        case .off: return "Conectar Canon"
        case .working: return "Conectando…"
        case .failed: return "Não conectou"
        case .ready(let name): return name
        }
    }

    private var modes: some View {
        HStack(spacing: 0) {
            modeButton("De lado", .line)
            modeButton("De frente", .approach)
        }
        .padding(4)
        .frame(height: 44)
        .glass(Capsule(), sun: model.sun)
        .fixedSize()
    }

    private func modeButton(_ title: String, _ mode: TriggerMode) -> some View {
        let chosen = model.trigger.mode == mode
        return Button { model.trigger.mode = mode } label: {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(chosen == model.sun ? Color.white : Color.black)
                .padding(.horizontal, 13)
                .frame(height: 36)
                .background(Capsule().fill(chosen ? (model.sun ? Color.black : Color.white) : Color.clear))
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    @ViewBuilder
    private var focusChip: some View {
        switch model.focusState {
        case .off:
            EmptyView()
        case .following:
            HStack(spacing: 6) {
                Image(systemName: "viewfinder").foregroundStyle(model.sun ? Color.black : accent)
                Text("Foco contínuo")
            }
            .font(.footnote.weight(.semibold))
            .padding(.horizontal, 13)
            .frame(height: 34)
            .glass(Capsule(), sun: model.sun)
        case .needsServo:
            warning("Foco só na hora da foto. Para acompanhar, use M, Av, Tv ou Fv na Canon e escolha Servo AF.")
        case .manual:
            warning("A lente ou a Canon está em foco manual (MF).")
        case .unavailable:
            warning("A Canon não manteve o foco contínuo. Está focando só na hora da foto.")
        }
    }

    private func warning(_ text: String) -> some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.black)
            .lineLimit(4)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 16).fill(Color(red: 1, green: 0.76, blue: 0.24)))
            .frame(maxWidth: 300, alignment: .leading)
    }

    private func shotCard(_ card: ShotCard) -> some View {
        HStack(spacing: 10) {
            if let image = card.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 84, maxHeight: 62)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            Text("Foto \(card.number)").font(.subheadline.weight(.semibold)).monospacedDigit()
        }
        .padding(9)
        .padding(.trailing, 6)
        .glass(RoundedRectangle(cornerRadius: 18), sun: model.sun)
        .fixedSize()
        .transition(.opacity)
        .accessibilityElement(children: .combine)
    }

    private var counter: some View {
        HStack(spacing: 11) {
            Text("\(model.total)").font(.system(size: 42, weight: .semibold, design: .rounded)).monospacedDigit()
            VStack(alignment: .leading, spacing: 1) {
                Text(model.total == 1 ? "corredor" : "corredores").font(.subheadline.weight(.medium))
                Text(counts).font(.caption2).opacity(0.8)
                Text("\(Int(model.fps.rounded())) quadros/s").font(.caption2).monospacedDigit().opacity(0.8)
            }
            .lineLimit(1)
        }
        .padding(.leading, 22)
        .padding(.trailing, 24)
        .frame(height: 72)
        .glass(Capsule(), sun: model.sun)
        .fixedSize()
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }

    private var turnButton: some View {
        Button { model.turnImage() } label: {
            Image(systemName: "rotate.right")
                .font(.title3.weight(.semibold))
                .frame(width: 54, height: 54)
                .glass(Circle(), sun: model.sun)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("Girar a imagem da Canon")
    }

    @ViewBuilder
    private var dockItems: some View {
        dockIcon("slider.horizontal.3", "Ajustes") { showSettings = true }
        Spacer(minLength: 4)
        Button { model.armed.toggle() } label: {
            VStack(spacing: 2) {
                Image(systemName: model.armed ? "stop.fill" : "bolt.fill").font(.system(size: 28, weight: .bold))
                Text(armLabel).font(.system(size: 13, weight: .bold))
            }
            .foregroundStyle(model.armed ? Color.white : Color.black)
            .frame(width: 84, height: 84)
            .background(Circle().fill(model.armed ? Color(red: 0.85, green: 0.16, blue: 0.14) : accent))
            .overlay(Circle().stroke(model.sun ? Color.black : Color.white, lineWidth: 4))
        }
        .buttonStyle(PressStyle())
        .disabled(waitsForCanon && !model.armed)
        .opacity(waitsForCanon && !model.armed ? 0.4 : 1)
        Spacer(minLength: 4)
        dockIcon("camera", "Testar") { model.shoot() }
            .disabled(waitsForCanon)
            .opacity(waitsForCanon ? 0.4 : 1)
            .accessibilityLabel("Foto de teste")
    }

    private func dockIcon(_ symbol: String, _ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 22, weight: .semibold)).frame(height: 26)
                Text(title).font(.system(size: 12, weight: .semibold))
            }
            .frame(width: 72, height: 64)
        }
        .buttonStyle(PressStyle())
    }

    /// A tela inteira acende na hora do disparo, para dar para ver de longe.
    private var edge: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 54).stroke(accent, lineWidth: 34).blur(radius: 16)
            RoundedRectangle(cornerRadius: 54).stroke(accent, lineWidth: 10)
        }
        .allowsHitTesting(false)
    }

    // MARK: Textos

    /// Com a imagem da Canon não há o que fazer antes de ela conectar.
    private var waitsForCanon: Bool { model.source == .canon && !model.linkState.isReady }

    private var armLabel: String {
        if model.armed { return "Parar" }
        return model.linkState.isReady || model.source == .canon ? "Iniciar" : "Ensaiar"
    }

    private var isWorking: Bool {
        if case .working = model.linkState { return true }
        return false
    }

    private var statusColor: Color {
        switch model.linkState {
        case .off: return .gray
        case .working: return .yellow
        case .ready: return model.sun ? Color(red: 0, green: 0.55, blue: 0.2) : accent
        case .failed: return .red
        }
    }

    private var counts: String {
        var text = model.photos == 1 ? "1 disparo" : "\(model.photos) disparos"
        if model.misses > 0 { text += " · \(model.misses) falhas" }
        if let delay = model.lastDelay { text += " · \(Int(delay * 1000)) ms" }
        return text
    }
}

/// Imagem da Canon (ou do iPhone) com os corredores e a linha. Arraste para mover a linha.
struct LiveView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack(alignment: .topLeading) {
                if model.source == .canon {
                    CanonPreview(screen: model.canonScreen)
                } else {
                    CameraPreview(camera: model.camera)
                }
                if model.source == .canon, !model.hasImage {
                    connectCard.frame(width: size.width, height: size.height)
                } else {
                    target(size)
                    ForEach(model.runners) { runner in mark(runner, size) }
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 4).onChanged { drag in
                guard size.width > 0, size.height > 0, model.hasImage else { return }
                if model.trigger.mode == .line {
                    model.trigger.lineX = min(max(Double(drag.location.x / size.width), 0.05), 0.95)
                } else {
                    let fromMiddle = Double(abs(drag.location.y / size.height - 0.5) * 2)
                    model.trigger.targetHeight = min(max(fromMiddle, 0.2), 0.95)
                }
            })
            .clipped()
        }
    }

    // MARK: Ponto da foto

    @ViewBuilder
    private func target(_ size: CGSize) -> some View {
        let color = model.armed ? accent : Color.white
        if model.trigger.mode == .line {
            let x = CGFloat(model.trigger.lineX) * size.width
            Rectangle()
                .fill(LinearGradient(stops: [.init(color: color.opacity(0), location: 0), .init(color: color, location: 0.18),
                                             .init(color: color, location: 0.84), .init(color: color.opacity(0), location: 1)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 4, height: size.height)
                .shadow(color: .black.opacity(0.5), radius: 3)
                .position(x: x, y: size.height / 2)
            Image(systemName: "arrow.left.and.right")
                .font(.system(size: 15, weight: .bold))
                .frame(width: 40, height: 40)
                .glass(Circle(), sun: model.sun)
                .position(x: x, y: size.height * 0.66)
        } else {
            let h = CGFloat(model.trigger.targetHeight) * size.height
            RoundedRectangle(cornerRadius: 14)
                .stroke(color, style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [12, 10]))
                .shadow(color: .black.opacity(0.5), radius: 3)
                .frame(width: h * 0.42, height: h)
                .position(x: size.width / 2, y: size.height / 2)
        }
    }

    // MARK: Corredor

    /// Anel no chão e, acima da cabeça, quanto falta para a foto.
    @ViewBuilder
    private func mark(_ runner: RunnerMark, _ size: CGSize) -> some View {
        let box = runner.box
        let middle = CGFloat(box.centerX) * size.width
        let feet = CGFloat(box.y + box.height) * size.height
        let width = max(CGFloat(box.width) * size.width * 1.25, 34)
        let color = runner.done ? accent : Color.white
        ZStack {
            Ellipse().stroke(Color.black.opacity(0.35), lineWidth: 7)
            Ellipse().stroke(color, lineWidth: 3)
        }
        .frame(width: width, height: width * 0.24)
        .position(x: middle, y: min(feet, size.height - width * 0.12))
        if let text = label(runner) {
            Text(text)
                .font(.footnote.weight(.bold)).monospacedDigit()
                .foregroundStyle(Color.black)
                .padding(.horizontal, 11)
                .frame(height: 28)
                .background(Capsule().fill(color))
                .fixedSize()
                .position(x: min(max(middle, 40), max(size.width - 40, 40)),
                          y: max(CGFloat(box.y) * size.height - 20, 16))
        }
    }

    private func label(_ runner: RunnerMark) -> String? {
        if let seconds = runner.seconds, seconds < 3 {
            return String(format: "%.1f s", seconds).replacingOccurrences(of: ".", with: ",")
        }
        // Com muita gente, uma etiqueta em cada pessoa só atrapalha.
        return !model.armed && model.runners.count <= 3 ? "Corredor" : nil
    }

    // MARK: Sem imagem

    private var connectCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "camera.aperture").font(.system(size: 36, weight: .light))
            Text(title).font(.headline)
            Text(detail).font(.footnote).multilineTextAlignment(.center).opacity(0.85)
            if !model.linkState.isReady {
                Button(isWorking ? "Cancelar" : model.kind == .usb ? "Conectar pelo cabo" : "Conectar por Wi-Fi") {
                    isWorking ? model.disconnect() : model.connect()
                }
                .font(.headline)
                .foregroundStyle(Color.black)
                .padding(.horizontal, 24)
                .frame(height: 48)
                .background(Capsule().fill(isWorking ? Color.white : accent))
                .buttonStyle(PressStyle())
                .padding(.top, 4)
            }
        }
        .foregroundStyle(Color.white)
        .padding(16)
        .frame(maxWidth: 330)
    }

    private var isWorking: Bool {
        if case .working = model.linkState { return true }
        return false
    }

    private var title: String {
        switch model.linkState {
        case .off: return "Conecte a Canon"
        case .working: return "Conectando…"
        case .failed: return "Não conectou"
        case .ready: return "Esperando a imagem"
        }
    }

    private var detail: String {
        switch model.linkState {
        case .off: return "Ligue a câmera em modo foto. A imagem dela aparece aqui."
        case .working(let text), .failed(let text): return text
        case .ready: return "Deixe a Canon em modo foto, fora do menu e do play."
        }
    }
}
