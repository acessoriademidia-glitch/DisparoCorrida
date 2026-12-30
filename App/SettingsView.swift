import SwiftUI
import DisparoCore

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Imagem", selection: $model.source) {
                        Text("Câmera Canon").tag(ImageSource.canon)
                        Text("iPhone").tag(ImageSource.iphone)
                    }
                    .pickerStyle(.segmented)
                    if model.source == .canon {
                        Picker("Posição da Canon", selection: $model.position) {
                            Text("Deitada").tag(CameraPosition.landscape)
                            Text("Em pé, punho para cima").tag(CameraPosition.gripUp)
                            Text("Em pé, punho para baixo").tag(CameraPosition.gripDown)
                        }
                    } else {
                        Picker("Zoom", selection: $model.zoom) {
                            Text("0,5×").tag(0.5)
                            Text("1×").tag(1.0)
                            Text("2×").tag(2.0)
                            Text("4×").tag(4.0)
                        }
                        .pickerStyle(.segmented)
                    }
                } header: {
                    Text("Imagem na tela")
                } footer: {
                    Text(model.source == .canon
                         ? "Mostra o que a Canon está vendo. Se ela estiver em pé, gire a imagem aqui ou no botão de girar da tela principal."
                         : "Usa a câmera do iPhone para ver os corredores. A Canon só fotografa.")
                }

                Section {
                    Picker("Ligação", selection: $model.kind) {
                        Text("Cabo USB-C").tag(LinkKind.usb)
                        Text("Wi-Fi").tag(LinkKind.wifi)
                    }
                    .pickerStyle(.segmented)
                    if model.kind == .wifi {
                        TextField("Endereço, ex.: 192.168.1.2:8080", text: $model.address)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                } header: {
                    Text("Ligação com a Canon")
                } footer: {
                    Text(model.kind == .usb
                         ? "Use um cabo USB-C de dados. Com o cartão quase vazio a conexão é mais rápida."
                         : "O Wi-Fi exige ativar a CCAPI na câmera, uma vez, pelo site da Canon. O endereço aparece na tela da câmera.")
                }

                Section {
                    Picker("Modo", selection: $model.trigger.mode) {
                        Text("Passando de lado").tag(TriggerMode.line)
                        Text("Vindo de frente").tag(TriggerMode.approach)
                    }
                    if model.trigger.mode == .line {
                        Picker("Sentido", selection: $model.trigger.direction) {
                            Text("Os dois").tag(TriggerDirection.both)
                            Text("Esquerda → direita").tag(TriggerDirection.leftToRight)
                            Text("Direita → esquerda").tag(TriggerDirection.rightToLeft)
                        }
                    }
                    Stepper(value: $model.trigger.lead, in: 0...0.6, step: 0.01) {
                        HStack {
                            Text("Antecipar")
                            Spacer()
                            Text("\(Int((model.trigger.lead * 1000).rounded())) ms").foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                    slider("Ignorar pessoas menores que", $model.trigger.minHeight, 0.05...0.5,
                           "\(Int(model.trigger.minHeight * 100))%")
                    slider("Intervalo entre disparos", $model.trigger.cooldown, 0.1...2,
                           String(format: "%.1f s", model.trigger.cooldown))
                } header: {
                    Text("Quando disparar")
                } footer: {
                    Text("Se a pessoa sai depois do ponto na foto, aumente \"Antecipar\". Se sai antes, diminua.")
                }

                Section {
                    Picker("Foco", selection: $model.focus) {
                        Text("Contínuo").tag(FocusStyle.continuous)
                        Text("Só na foto").tag(FocusStyle.onShot)
                        Text("Desligado").tag(FocusStyle.off)
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Foco")
                } footer: {
                    Text(focusHelp)
                }

                Section {
                    slider("Segurar o botão", $model.hold, 0.05...2, String(format: "%.2f s", model.hold))
                } header: {
                    Text("Foto")
                } footer: {
                    Text("Para sequência, ponha a câmera em disparo contínuo e aumente \"Segurar o botão\".")
                }

                Section {
                    Toggle("Cores para sol forte", isOn: $model.sun)
                } header: {
                    Text("Aparência")
                } footer: {
                    Text("Troca o vidro por botões brancos com letras pretas, mais fáceis de ver na rua.")
                }

                Section {
                    Button("Zerar contagem", role: .destructive) { model.resetCount() }
                    if model.linkState.isReady {
                        Button("Desconectar câmera", role: .destructive) { model.disconnect() }
                    }
                }
            }
            .navigationTitle("Ajustes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Pronto") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
    }

    private var focusHelp: String {
        switch model.focus {
        case .continuous:
            return "Depois de tocar em Iniciar, a Canon foca sem parar até a hora da foto, em Servo AF. Ao parar, ela volta ao modo de foco de antes. Gasta mais bateria."
        case .onShot: return "A Canon só foca no instante do disparo. A foto pode atrasar."
        case .off: return "A Canon não foca. Deixe o foco pronto no ponto da foto."
        }
    }

    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>,
                        _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(text).foregroundStyle(.secondary).monospacedDigit()
            }
            Slider(value: value, in: range).accessibilityLabel(title)
        }
    }
}
