import SwiftUI
import AVFoundation
import DisparoCore

private let accent = Color(red: 0.18, green: 0.90, blue: 0.38)

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    @State private var showSettings = false

    var body: some View {
        HStack(spacing: 14) {
            LiveView()
            panel.frame(width: 236)
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
        .sheet(isPresented: $showSettings) { SettingsView().environmentObject(model) }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle().fill(statusColor).frame(width: 10, height: 10)
                Text(model.linkState.text).font(.footnote).lineLimit(2)
                Spacer(minLength: 0)
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape.fill").font(.title3).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Ajustes")
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(model.total)").font(.system(size: 52, weight: .bold, design: .rounded)).monospacedDigit()
                Text("corredores").font(.subheadline).foregroundStyle(.secondary)
            }
            Text(counts).font(.caption).foregroundStyle(.secondary)
            if let message = model.message {
                Text(message).font(.caption).foregroundStyle(.orange).lineLimit(3)
            }
            Spacer(minLength: 0)
            if !model.linkState.isReady {
                Button(connectLabel) { isWorking ? model.disconnect() : model.connect() }
                    .buttonStyle(PanelButton(filled: false))
            }
            Button("Foto de teste") { model.shoot() }
                .buttonStyle(PanelButton(filled: false))
            Button(model.armed ? "Parar" : (model.linkState.isReady ? "Iniciar disparo" : "Ensaiar sem câmera")) {
                model.armed.toggle()
            }
            .buttonStyle(PanelButton(filled: true, color: model.armed ? .red : accent))
        }
    }

    private var isWorking: Bool {
        if case .working = model.linkState { return true }
        return false
    }

    private var connectLabel: String {
        if isWorking { return "Cancelar" }
        return model.kind == .usb ? "Conectar pelo cabo" : "Conectar por Wi-Fi"
    }

    private var statusColor: Color {
        switch model.linkState {
        case .off: return .gray
        case .working: return .yellow
        case .ready: return accent
        case .failed: return .red
        }
    }

    private var counts: String {
        var text = "\(model.photos) disparos"
        if model.misses > 0 { text += " · \(model.misses) falhas" }
        if let delay = model.lastDelay { text += " · \(Int(delay * 1000)) ms" }
        return text
    }
}

struct PanelButton: ButtonStyle {
    var filled: Bool
    var color: Color = accent

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(filled ? Color.black : Color.white)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(RoundedRectangle(cornerRadius: 12).fill(filled ? color : Color.white.opacity(0.14)))
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// Imagem do iPhone com os quadrados e a linha. Arraste para mover a linha.
struct LiveView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack(alignment: .topLeading) {
                CameraPreview(camera: model.camera)
                ForEach(Array(model.people.enumerated()), id: \.offset) { _, p in
                    Rectangle()
                        .stroke(Color.yellow, lineWidth: 2)
                        .frame(width: CGFloat(p.width) * size.width, height: CGFloat(p.height) * size.height)
                        .offset(x: CGFloat(p.x) * size.width, y: CGFloat(p.y) * size.height)
                }
                if model.trigger.mode == .line {
                    Rectangle()
                        .fill(model.armed ? accent : Color.white)
                        .frame(width: 3, height: size.height)
                        .offset(x: CGFloat(model.trigger.lineX) * size.width - 1.5)
                } else {
                    let h = CGFloat(model.trigger.targetHeight) * size.height
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(model.armed ? accent : Color.white, style: StrokeStyle(lineWidth: 3, dash: [10, 8]))
                        .frame(width: h * 0.42, height: h)
                        .offset(x: (size.width - h * 0.42) / 2, y: (size.height - h) / 2)
                }
                Text("\(Int(model.fps.rounded())) quadros/s")
                    .font(.caption2).monospacedDigit()
                    .padding(6)
                    .background(Color.black.opacity(0.55))
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                guard size.width > 0, size.height > 0 else { return }
                if model.trigger.mode == .line {
                    model.trigger.lineX = min(max(Double(drag.location.x / size.width), 0.05), 0.95)
                } else {
                    let fromMiddle = Double(abs(drag.location.y / size.height - 0.5) * 2)
                    model.trigger.targetHeight = min(max(fromMiddle, 0.2), 0.95)
                }
            })
            .overlay(Rectangle().stroke(accent, lineWidth: model.flash ? 10 : 0))
            .clipped()
        }
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
    }
}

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
