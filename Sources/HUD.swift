import AppKit
import ScreenCaptureKit
import SwiftUI

struct Frost: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

struct Switcher: View {
    let items: [Item]
    let index: Int
    let visible: Int
    let look: Appearance
    var body: some View {
        let first = min(max(0, index - visible / 2), items.count - visible)
        VStack(spacing: 10) {
            if look.thumbnails == true, let pid = items[index].previewPID ?? items[index].app?.processIdentifier,
                CGPreflightScreenCaptureAccess()
            {
                WindowCard(pid: pid, title: items[index].previewPID == nil ? nil : items[index].name)
            }
            HStack(spacing: look.gap) {
                ForEach(first..<(first + visible), id: \.self) { i in
                    Image(nsImage: items[i].icon).resizable().interpolation(.high)
                        .frame(width: look.size, height: look.size)
                        .scaleEffect(index == i ? 1 : 0.84)
                        .frame(width: look.size + 16, height: look.size + 16)
                        .background(
                            Color(hue: look.hue, saturation: 0.72, brightness: 1).opacity(index == i ? 0.56 : 0),
                            in: RoundedRectangle(cornerRadius: 18)
                        )
                        .opacity(index == i ? 1 : 0.78)
                }
            }
            HStack(spacing: 10) {
                if look.names { Text(items[index].name).font(.system(size: 15, weight: .semibold)).lineLimit(1) }
                if visible < items.count {
                    Text("\(index+1) / \(items.count)").monospacedDigit().foregroundStyle(.secondary)
                }
            }
            Text(
                look.windowMode == true
                    ? tr("Окна — поперёк · Отмена — Esc", "Move across for windows · Esc cancels")
                    : tr("Отмена — свайп к центру или Esc", "Swipe inward or press Esc to cancel")
            )
            .font(.system(size: 12)).foregroundStyle(.secondary)
        }
        .animation(.spring(response: 0.19, dampingFraction: 0.86), value: index)
    }
}

final class HUD {
    var look = Appearance()
    private let panel = NSPanel(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private let host = NSHostingView(rootView: AnyView(EmptyView()))
    var isVisible: Bool { panel.isVisible }
    private var revision = 0
    init() {
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        host.sizingOptions = []
        panel.contentView = host
    }
    var screen: NSRect {
        (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 900, height: 700)
    }
    func present<V: View>(_ view: V, _ w: Double, _ h: Double) {
        revision += 1
        let box = RoundedRectangle(cornerRadius: look.radius, style: .continuous)
        panel.appearance = look.scheme.map { NSAppearance(named: $0 == .dark ? .darkAqua : .aqua)! }
        host.rootView = AnyView(
            view.frame(width: w, height: h).background(
                look.style == .glass ? Color.clear : Color.primary.opacity(0.06), in: box
            )
            .foregroundStyle(.primary).pane(look, radius: look.radius)
            .clipShape(box).overlay(box.strokeBorder(.white.opacity(0.19))).preferredColorScheme(look.scheme))
        let frame = screen
        var x = frame.midX - w / 2
        var y = frame.midY - h / 2
        switch look.style == .notch ? Position.notch : look.position {
        case .center: break
        case .left: x = frame.minX + 24
        case .right: x = frame.maxX - w - 24
        case .bottom: y = frame.minY + 24
        case .cursor:
            x = NSEvent.mouseLocation.x + 16
            y = NSEvent.mouseLocation.y + 16
        case .notch: y = frame.maxY - h
        }
        let rect = NSRect(
            x: max(frame.minX, min(x, frame.maxX - w)), y: max(frame.minY, min(y, frame.maxY - h)), width: w,
            height: h
        ).integral
        if panel.frame != rect { panel.setFrame(rect, display: true) }
        if !panel.isVisible {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.11
                panel.animator().alphaValue = look.opacity
            }
        } else {
            panel.alphaValue = look.opacity
        }
    }
    func message(_ text: String) {
        present(
            Text(text).multilineTextAlignment(.center).font(.system(size: 15, weight: .medium)).padding(), 370, 86)
        hide(after: 1.8)
    }
    func selection(_ items: [Item], _ index: Int) {
        let preview =
            look.thumbnails == true && (items[index].previewPID != nil || items[index].app != nil)
            && CGPreflightScreenCaptureAccess()
        let stride = look.size + 16 + look.gap
        let n = min(items.count, 10, max(1, Int((screen.width - 70) / stride)))
        present(
            Switcher(items: items, index: index, visible: n, look: look), max(270, Double(n) * stride + 34),
            look.size + (preview ? 246 : 110))
    }
    func wheel(_ items: [Item], _ index: Int, _ ready: Bool) {
        let look = self.look
        let d = min(420.0, screen.height - 20)
        let size = min(look.size, d * 1.9 / Double(items.count))
        present(
            ZStack {
                ForEach(items.indices, id: \.self) { i in
                    let angle = Double(i) * 2 * Double.pi / Double(items.count)
                    Image(nsImage: items[i].icon).resizable().frame(width: size, height: size).padding(6)
                        .background(
                            Color(hue: look.hue, saturation: 0.7, brightness: 1).opacity(
                                ready && i == index ? 0.8 : 0), in: Circle()
                        )
                        .offset(x: sin(angle) * d * 0.36, y: -cos(angle) * d * 0.36)
                }
                Text(ready ? items[index].name : tr("Выберите направление", "Choose direction"))
                    .multilineTextAlignment(.center).frame(width: d * 0.42)
            }, d, d)
    }
    func gauge(_ action: Command, _ value: Double) {
        let color = Color(hue: look.hue, saturation: 0.6, brightness: 1)
        let symbol =
            action == .brightness
            ? "sun.max.fill"
            : action == .keyboard ? "keyboard" : value == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill"
        let percent = value > 0 ? max(1, Int((value * 100).rounded())) : 0
        let label = Text("\(percent)%").monospacedDigit()
        let icon = Image(systemName: symbol).font(.title2)
        switch look.style {
        case .minimal:
            present(
                HStack {
                    icon
                    label
                }, 130, 52)
        case .ring:
            present(
                ZStack {
                    Circle().stroke(.primary.opacity(0.16), lineWidth: 9)
                    Circle().trim(from: 0, to: value).stroke(
                        color, style: StrokeStyle(lineWidth: 9, lineCap: .round)
                    ).rotationEffect(.degrees(-90))
                    VStack {
                        icon
                        label
                    }
                }.padding(18), 136, 136)
        case .vertical:
            present(
                VStack(spacing: 12) {
                    icon
                    ZStack(alignment: .bottom) {
                        Capsule().fill(.primary.opacity(0.16))
                        Capsule().fill(color).frame(height: 150 * value)
                    }.frame(width: 12, height: 150)
                    label
                }, 80, 254)
        default:
            present(
                HStack(spacing: 14) {
                    icon
                    ZStack(alignment: .leading) {
                        Capsule().fill(.primary.opacity(0.16))
                        Capsule().fill(color).frame(width: 174 * value)
                    }.frame(width: 174, height: 8)
                    label.frame(width: 48)
                }, 330, look.style == .notch ? 48 : 76)
        }
    }
    func hide(after delay: Double = 0) {
        let token = revision
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [self] in
            guard token == revision else { return }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.13
                panel.animator().alphaValue = 0
            } completionHandler: { [self] in
                if token == revision {
                    panel.orderOut(nil)
                    panel.appearance = look.scheme.map { NSAppearance(named: $0 == .dark ? .darkAqua : .aqua)! }
                    host.rootView = AnyView(EmptyView())
                }
            }
        }
    }
}

private struct WindowCard: View {
    let pid: pid_t
    let title: String?
    @State private var image: CGImage?
    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 2).resizable().scaledToFit()
            } else {
                Image(systemName: "macwindow").font(.largeTitle).foregroundStyle(.secondary)
            }
        }.frame(width: 236, height: 126).clipShape(RoundedRectangle(cornerRadius: 10))
            .task(id: "\(pid)-\(title ?? "")") {
                image = nil
                do {
                    try await Task.sleep(nanoseconds: 160_000_000)
                    guard CGPreflightScreenCaptureAccess() else { return }
                    let content = try await SCShareableContent.excludingDesktopWindows(
                        true, onScreenWindowsOnly: true)
                    guard !Task.isCancelled,
                        let window = content.windows.first(where: {
                            $0.owningApplication?.processID == pid && $0.windowLayer == 0
                                && (title == nil || title == $0.title)
                        })
                    else { return }
                    let configuration = SCStreamConfiguration()
                    configuration.width = 480
                    configuration.height = min(
                        960, max(1, Int(480 * window.frame.height / max(1, window.frame.width))))
                    configuration.showsCursor = false
                    let result = try await SCScreenshotManager.captureImage(
                        contentFilter: SCContentFilter(desktopIndependentWindow: window),
                        configuration: configuration)
                    if !Task.isCancelled { image = result }
                } catch { image = nil }
            }
    }
}
