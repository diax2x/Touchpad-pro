import AppKit
import SwiftUI

extension Appearance {
    var accent: Color { Color(hue: hue, saturation: 0.87, brightness: 0.90) }
    var scheme: ColorScheme? {
        switch glass.theme {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

struct GlassPane: ViewModifier {
    let look: Appearance
    var radius: Double?
    var interactive = false
    @Environment(\.accessibilityReduceTransparency) var solid
    @Environment(\.colorScheme) var scheme
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius ?? look.glass.curvature, style: .continuous)
        let tint = look.accent.opacity(look.glass.intensity * 0.26)
        let wash = Color(nsColor: .windowBackgroundColor).opacity(
            0.06 + look.glass.density * (look.glass.material == .clear ? 0.46 : 0.77))
        if solid {
            content.background(Color(nsColor: .windowBackgroundColor), in: shape).overlay(
                shape.strokeBorder(.primary.opacity(0.13)))
        } else {
            #if compiler(>=6.2)
                if #available(macOS 26.0, *), look.glass.material != .frosted {
                    let style: Glass = look.glass.material == .clear ? .clear : .regular
                    content.background(wash, in: shape)
                        .glassEffect(style.tint(tint).interactive(interactive), in: shape)
                        .overlay(
                            shape.strokeBorder(
                                LinearGradient(
                                    colors: [.white.opacity(0.28), .white.opacity(0.04), .white.opacity(0.18)],
                                    startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8
                            ).allowsHitTesting(false))
                } else {
                    fallback(content, shape: shape, tint: tint)
                }
            #else
                fallback(content, shape: shape, tint: tint)
            #endif
        }
    }
    func fallback(_ content: Content, shape: RoundedRectangle, tint: Color) -> some View {
        content.background(tint, in: shape).background(
            Color(nsColor: .windowBackgroundColor).opacity(look.glass.density * 0.8), in: shape
        ).background(.regularMaterial, in: shape)
            .overlay(shape.strokeBorder(.white.opacity(0.24)))
            .shadow(color: .black.opacity(0.08), radius: 12, y: 4)
    }
}
extension View {
    func pane(_ look: Appearance, radius: Double? = nil, interactive: Bool = false) -> some View {
        modifier(GlassPane(look: look, radius: radius, interactive: interactive))
    }
    @ViewBuilder func glassButton() -> some View {
        #if compiler(>=6.2)
            if #available(macOS 26.0, *) { self.buttonStyle(.glass) } else { self.buttonStyle(.bordered) }
        #else
            self.buttonStyle(.bordered)
        #endif
    }
}
struct Aurora: View {
    let look: Appearance
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var solid
    var body: some View {
        let light = scheme == .light
        let strength = solid ? 0 : look.glass.backdrop
        let blue = Color(hue: look.hue, saturation: 0.78, brightness: 0.97)
        let violet = Color(
            hue: (look.hue + 0.15).truncatingRemainder(dividingBy: 1), saturation: 0.72, brightness: 0.95)
        let aqua = Color(
            hue: (look.hue + 0.91).truncatingRemainder(dividingBy: 1), saturation: 0.68, brightness: 0.94)
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            MeshGradient(
                width: 3, height: 3,
                points: [
                    .init(0, 0), .init(0.55, 0), .init(1, 0),
                    .init(0, 0.65), .init(0.43, 0.54), .init(1, 0.38),
                    .init(0, 1), .init(0.58, 1), .init(1, 1),
                ],
                colors: [
                    blue, .clear, violet.opacity(0.35), aqua.opacity(0.5), blue.opacity(0.54), .clear,
                    violet.opacity(0.9), .clear, aqua.opacity(0.56),
                ]
            )
            .opacity(strength * (light ? 0.62 : 0.53))
            Canvas { context, size in
                let w = size.width
                let h = size.height
                for i in 0...2 {
                    let k = CGFloat(i)
                    var band = Path()
                    band.move(to: CGPoint(x: 0, y: h * (0.39 + k * 0.18)))
                    band.addCurve(
                        to: CGPoint(x: w, y: h * (0.26 + k * 0.1)),
                        control1: CGPoint(x: w * 0.46, y: h * (1.3 - k * 0.09)),
                        control2: CGPoint(x: w * 0.57, y: h * (0.1 + k * 0.21)))
                    band.addLine(to: CGPoint(x: w, y: h))
                    band.addLine(to: CGPoint(x: 0, y: h))
                    band.closeSubpath()
                    let gradient = Gradient(colors: [
                        violet.opacity(0.7), blue.opacity(0.7), aqua.opacity(0.85), .clear,
                    ])
                    context.fill(
                        band,
                        with: .linearGradient(
                            gradient, startPoint: CGPoint(x: 0, y: h * 0.5), endPoint: CGPoint(x: w, y: h * 0.95)))
                }
            }.opacity(strength * (light ? 0.68 : 0.78)).blur(radius: 14).clipped()
        }.ignoresSafeArea().allowsHitTesting(false)
    }
}
