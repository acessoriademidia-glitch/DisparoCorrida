#if targetEnvironment(simulator)
import SwiftUI
import UIKit
import DisparoCore

/// Só no simulador: enche a tela com um quadro desenhado, para conferir o visual sem câmera.
extension AppModel {
    func demo() {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-demo"), i + 1 < args.count else { return }
        let name = args[i + 1]
        sun = name.contains("sol")
        trigger.mode = name.contains("frente") ? .approach : .line
        let wide = name.contains("deitado")
        let mask: UIInterfaceOrientationMask = wide ? .landscapeRight : .portrait
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene
            scene?.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
        }
        if name.contains("sem") { return }
        linkState = .ready("Canon EOS R8 · cabo")
        let tallImage = name.contains("canonempe")
        let size = tallImage ? CGSize(width: 640, height: 960) : CGSize(width: 960, height: 640)
        let image = UIGraphicsImageRenderer(size: size).image { c in
            UIColor(red: 0.55, green: 0.72, blue: 0.85, alpha: 1).setFill(); c.fill(CGRect(origin: .zero, size: size))
            UIColor(red: 0.35, green: 0.5, blue: 0.3, alpha: 1).setFill()
            c.fill(CGRect(x: 0, y: size.height * 0.45, width: size.width, height: size.height * 0.2))
            UIColor(white: 0.55, alpha: 1).setFill()
            c.fill(CGRect(x: 0, y: size.height * 0.62, width: size.width, height: size.height * 0.38))
            UIColor(red: 0.9, green: 0.35, blue: 0.15, alpha: 1).setFill()
            for x in [0.28, 0.62] {
                let h = size.height * 0.45
                c.cgContext.fillEllipse(in: CGRect(x: size.width * x + h * 0.1, y: size.height * 0.36, width: h * 0.16, height: h * 0.18))
                c.fill(CGRect(x: size.width * x + h * 0.06, y: size.height * 0.36 + h * 0.2, width: h * 0.24, height: h * 0.8))
            }
        }
        canonScreen.show(image)
        aspect = Double(size.width / size.height)
        hasImage = true
        fps = 24
        total = 37
        photos = 38
        lastDelay = 0.12
        let w = 0.36 * 0.45 * Double(size.height / size.width)
        let live = name.contains("ligado")
        if live { armed = true; focusState = .following; card = ShotCard(number: 38, image: image) }
        if name.contains("aviso") { focusState = .needsServo }
        flash = name.contains("flash")
        runners = [RunnerMark(id: 1, box: PersonBox(x: 0.28, y: 0.36, width: w, height: 0.45), seconds: live ? 0.6 : nil),
                   RunnerMark(id: 2, box: PersonBox(x: 0.62, y: 0.36, width: w, height: 0.45), seconds: nil, done: live)]
    }
}
#endif
