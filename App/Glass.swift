import SwiftUI

let accent = Color(red: 0.18, green: 0.90, blue: 0.38)

/// Vidro sobre a imagem; com "Cores para sol forte", vira branco sólido com letras pretas.
struct GlassSurface<S: Shape>: ViewModifier {
    let shape: S
    let sun: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if sun {
            content
                .foregroundStyle(Color.black)
                .background(shape.fill(Color.white))
                .overlay(shape.stroke(Color.black.opacity(0.35), lineWidth: 1))
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                content
                    .foregroundStyle(Color.white)
                    .glassEffect(.regular, in: shape)
            } else {
                material(content)
            }
            #else
            material(content)
            #endif
        }
    }

    private func material(_ content: Content) -> some View {
        content
            .foregroundStyle(Color.white)
            .background(shape.fill(.ultraThinMaterial))
            .overlay(shape.stroke(Color.white.opacity(0.26), lineWidth: 1))
    }
}

extension View {
    func glass<S: Shape>(_ shape: S, sun: Bool) -> some View {
        modifier(GlassSurface(shape: shape, sun: sun))
    }
}

/// Botão que só escurece ao toque.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.55 : 1)
    }
}
