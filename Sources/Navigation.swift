import SwiftUI

extension Page {
    var hint: String {
        switch self {
        case .zones:
            return tr(
                "Выберите клавишу, нажмите на участок трекпада и назначьте действие справа.",
                "Pick a key, click a trackpad area and choose an action on the right.")
        case .studio:
            return tr(
                "Протяните мышью, чтобы создать зону. В «Символах» запишите рисунок, в «Симуляторе» проверьте его. Калибровка подберёт чувствительность.",
                "Drag to draw a zone. Record a stroke in Symbols, try it in Simulator or tune sensitivity in Calibration."
            )
        case .profiles:
            return tr(
                "Создайте отдельный набор жестов для приложения. Без ограничения по приложению профиль работает везде.",
                "Create gestures for one app. Leave the app field empty to use a profile everywhere.")
        case .panels:
            return tr(
                "Соберите список приложений и назначьте его зоне. В панели вы выбираете один пункт, а последовательность выполняет все шаги по очереди.",
                "Build a list and assign it to a zone. A panel lets you choose one item. A sequence runs each step in order."
            )
        case .controls:
            return tr(
                "Случайные жесты при наборе текста? Увеличьте задержку после нажатия клавиш. Проверьте настройки для своего режима активации.",
                "Accidental gestures while typing? Increase the typing delay for your activation mode.")
        case .appearance:
            return tr(
                "Настройте стекло, размер значков и расположение меню. Нажмите «Показать панель», чтобы увидеть результат.",
                "Adjust glass, icon size and menu position. Use Show panel to preview the result.")
        case .system:
            return tr(
                "Если курсор движется, выключите «Тест» и проверьте универсальный доступ и фильтр курсора в диагностике.",
                "If the pointer moves, turn off Test and check Accessibility and the pointer filter in Diagnostics."
            )
        }
    }
    var icon: String {
        switch self {
        case .zones: return "rectangle.split.3x3"
        case .studio: return "pencil.and.outline"
        case .profiles: return "person.crop.circle"
        case .panels: return "square.grid.2x2.fill"
        case .controls: return "slider.horizontal.3"
        case .appearance: return "paintpalette.fill"
        case .system: return "gearshape.fill"
        }
    }
    var color: Color {
        switch self {
        case .zones: return .blue
        case .studio: return .purple
        case .profiles: return .indigo
        case .panels: return .orange
        case .controls: return .teal
        case .appearance: return .pink
        case .system: return .gray
        }
    }
}
struct NavigationRail: View {
    @Binding var page: Page
    @ObservedObject var engine: Engine
    let compact: Bool
    @Namespace var selection
    @State private var hovered: Page?
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    var look: Appearance { engine.prefs.appearance }
    func entry(_ item: Page) -> some View {
        let active = item == page
        return Button {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { page = item }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: item.icon).font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white).frame(width: 26, height: 26)
                    .background(item.color.gradient, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.white.opacity(0.25)))
                if !compact {
                    Text(item.title).font(.system(size: 14, weight: active ? .semibold : .regular))
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 10).frame(height: 40)
            .background {
                if active {
                    Capsule().fill(look.accent.opacity(0.20)).matchedGeometryEffect(id: "page", in: selection)
                } else if hovered == item {
                    Capsule().fill(.primary.opacity(0.055))
                }
            }.contentShape(Capsule())
        }.buttonStyle(.plain).help(item.title + " · " + item.hint).accessibilityLabel(item.title)
            .accessibilityAddTraits(active ? .isSelected : [])
            .onHover { if $0 { hovered = item } else if hovered == item { hovered = nil } }
    }
    var body: some View {
        VStack(alignment: compact ? .center : .leading, spacing: 4) {
            if !compact {
                Text("Touchpad Pro").font(.system(size: 18, weight: .bold)).padding(.horizontal, 12).padding(
                    .bottom, 19)
            }
            ForEach([Page.zones, .studio, .profiles, .panels], id: \.self) { entry($0) }
            Divider().padding(.horizontal, 10).padding(.vertical, 10)
            ForEach([Page.controls, .appearance, .system], id: \.self) { entry($0) }
            Spacer(minLength: 12)
            if !compact {
                Divider().padding(.horizontal, 10)
                HStack(spacing: 9) {
                    Image(systemName: "rectangle.bottomthird.inset.filled").font(.title2).foregroundStyle(
                        .secondary)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr("Трекпад", "Trackpad")).fontWeight(.medium)
                        HStack(spacing: 5) {
                            Circle().fill(engine.connected ? Color.green : .secondary).frame(
                                width: 6, height: 6)
                            Text(engine.connected ? tr("Подключён", "Connected") : tr("Неактивен", "Inactive"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }.padding(12)
            }
        }.padding(10).padding(.top, compact ? 12 : 20)
            .frame(width: compact ? 68 : 206).pane(look)
    }
}
struct SettingsTopBar: View {
    let page: Page
    let startTour: () -> Void
    @State private var showHint = false
    @ObservedObject var engine: Engine
    var body: some View {
        HStack(spacing: 16) {
            Text(page.title).font(.system(size: 25, weight: .bold)).frame(
                maxWidth: .infinity, alignment: .leading)
            Button {
                showHint.toggle()
            } label: {
                Image(systemName: "questionmark.circle").font(.title3)
            }.buttonStyle(.plain).help(tr("Подсказка по разделу", "Help for this section"))
                .accessibilityLabel(tr("Подсказка по разделу", "Help for this section"))
                .popover(isPresented: $showHint) {
                    VStack(alignment: .leading, spacing: 12) {
                        Label(page.title, systemImage: page.icon).font(.headline)
                        Text(page.hint).fixedSize(horizontal: false, vertical: true)
                        Button(tr("Показать обучение", "Show tutorial")) {
                            showHint = false
                            startTour()
                        }
                    }.padding(18).frame(width: 310)
                }
            if engine.paused != nil { Button(tr("Продолжить", "Resume")) { engine.pause(0) }.glassButton() }
            Toggle(isOn: $engine.testing) {
                Label(tr("Тест", "Test"), systemImage: engine.testing ? "stop.circle.fill" : "play.circle")
            }.toggleStyle(.button).tint(.orange).controlSize(.large)
                .help(
                    tr(
                        "Показывает распознанный жест без выполнения команды и фиксации курсора. Выключите для обычной работы.",
                        "Shows detected gestures without running actions or locking the pointer. Turn off for normal use."
                    ))
            HStack(spacing: 9) {
                Text(engine.config.enabled ? tr("Включено", "Enabled") : tr("Выключено", "Disabled"))
                    .fontWeight(
                        .medium)
                Toggle("", isOn: $engine.config.enabled).labelsHidden().toggleStyle(.switch).tint(.green)
            }.padding(.horizontal, 14).frame(height: 38).pane(engine.prefs.appearance, radius: 20)
        }.padding(.horizontal, 12).frame(height: 62)
    }
}

struct GlassControls: View {
    @Binding var look: Appearance
    @Environment(\.accessibilityReduceTransparency) var solid
    var body: some View {
        Section("Liquid Glass") {
            ZStack {
                Aurora(look: look)
                HStack(spacing: 16) {
                    Image(systemName: "speaker.wave.2.fill").font(.title2)
                    Capsule().fill(.primary.opacity(0.13)).frame(width: 164, height: 7)
                        .overlay(alignment: .leading) { Capsule().fill(look.accent.gradient).frame(width: 112) }
                    Text("68%").monospacedDigit().fontWeight(.medium)
                }.padding(22).pane(look)
            }.frame(height: 115).clipShape(RoundedRectangle(cornerRadius: 16))
            pick(tr("Тема", "Theme"), $look.glass.theme).pickerStyle(.segmented)
            pick(tr("Стекло", "Glass"), $look.glass.material).pickerStyle(.segmented)
            scale(tr("Плотность стекла", "Glass density"), $look.glass.density, 0...1)
            scale(tr("Оттенок стекла", "Glass tint"), $look.glass.intensity, 0...1)
            scale(tr("Насыщенность фона", "Background color"), $look.glass.backdrop, 0...1)
            scale(tr("Скругление стекла", "Glass corners"), $look.glass.curvature, 12...34, 1, " pt")
            if solid {
                Text(
                    tr("В macOS включено уменьшение прозрачности.", "Reduce Transparency is enabled in macOS.")
                )
                .foregroundStyle(.secondary)
            }
            if #unavailable(macOS 26) {
                Text(
                    tr(
                        "На этой версии macOS используется матовый материал.",
                        "This macOS version uses a frosted material.")
                ).foregroundStyle(.secondary)
            }
            Button(tr("Сбросить стекло", "Reset glass")) { look.glass = GlassSettings() }
        }
    }
}
