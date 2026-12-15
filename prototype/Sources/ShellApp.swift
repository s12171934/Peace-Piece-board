import AppKit
import SwiftUI

// Use the property wrapper when Command Line Tools ships without the @State macro plugin.
private typealias LocalState<Value> = SwiftUI.State<Value>

@main
struct ShellApp: App {
    @StateObject private var store = ShellStore()
    @LocalState private var systemScheme: ColorScheme?

    var body: some Scene {
        Window("보드", id: "main") {
            ShellView()
                .environmentObject(store)
                .preferredColorScheme(store.themeMode.colorScheme ?? systemScheme)
                .onReceive(NSApp.publisher(for: \.effectiveAppearance)) { appearance in
                    systemScheme = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .dark : .light
                }
                .frame(minWidth: 780, minHeight: 540)
        }
        .defaultSize(width: 960, height: 680)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("설정…") { store.page = .settings }
                    .keyboardShortcut(",")
            }
        }
    }
}

private extension ThemeMode {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

// Choose the higher-contrast text color independently for each editable surface.
private struct Swatch {
    let fill: Color
    let ink: Color

    init(_ hex: String) {
        let rgb = UInt32(hex.dropFirst(), radix: 16) ?? 0
        let r = Double(rgb >> 16) / 255
        let g = Double((rgb >> 8) & 255) / 255
        let b = Double(rgb & 255) / 255
        fill = Color(.sRGB, red: r, green: g, blue: b)
        func linear(_ c: Double) -> Double {
            c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        ink = luminance > 0.179 ? .black : .white
    }

    static func hex(for color: Color) -> String? {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        let bytes = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent].map {
            Int((min(1, max(0, $0)) * 255).rounded())
        }
        return String(format: "#%02X%02X%02X", bytes[0], bytes[1], bytes[2])
    }
}

private struct ShellColors {
    let background: Swatch
    let panel: Swatch
    let accent: Swatch

    init(_ palette: ThemePalette) {
        background = Swatch(palette.hex(for: .dominant))
        panel = Swatch(palette.hex(for: .secondary))
        accent = Swatch(palette.hex(for: .accent))
    }
}

private extension View {
    func panel(_ colors: ShellColors) -> some View {
        padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(colors.panel.ink)
            .background(colors.panel.fill, in: RoundedRectangle(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14).strokeBorder(colors.panel.ink.opacity(0.09))
            }
    }
}

private struct ShellView: View {
    @EnvironmentObject private var store: ShellStore
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let variant: PaletteVariant = scheme == .dark ? .dark : .light
        let colors = ShellColors(store.palette(variant))
        HStack(spacing: 0) {
            sidebar(colors)
            VStack(alignment: .leading, spacing: 20) {
                Text(store.page == .settings ? "보드 설정" : store.page.title)
                    .font(.largeTitle.bold())
                    .padding(.horizontal, 30)
                    .padding(.top, 24)

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        switch store.page {
                        case .home:
                            Text("설치한 피스가 없습니다.").panel(colors)
                        case .marketplace:
                            Text("등록된 피스가 없습니다.").panel(colors)
                        case .settings:
                            ShellSettings(variant: variant, colors: colors)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 30)
                    .padding(.bottom, 28)
                }
                .id(store.page)
            }
            .foregroundStyle(colors.background.ink)
            .background(colors.background.fill)
        }
    }

    private func sidebar(_ colors: ShellColors) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(store.menuOrder) { page in
                let selected = page == store.page
                Button {
                    store.page = page
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: page.systemImage).frame(width: 20)
                        Text(page.title)
                    }
                    .font(.system(size: 14, weight: selected ? .semibold : .regular))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .frame(height: 37)
                    .foregroundStyle(selected ? colors.accent.ink : colors.panel.ink)
                    .background(selected ? colors.accent.fill : .clear, in: RoundedRectangle(cornerRadius: 9))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 22)
        .frame(width: 196)
        .background(colors.panel.fill)
        .overlay(alignment: .trailing) { colors.panel.ink.opacity(0.1).frame(width: 1) }
    }
}

private extension PaletteRole {
    var usage: String {
        switch self {
        case .dominant: "본문 배경"
        case .secondary: "사이드바와 설정 카드"
        case .accent: "선택 메뉴와 주요 버튼"
        }
    }
}

private struct PaletteStrip: View {
    let colors: ShellColors

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4)
        GeometryReader { proxy in
            HStack(spacing: 0) {
                colors.background.fill.frame(width: proxy.size.width * 0.6)
                colors.panel.fill.frame(width: proxy.size.width * 0.3)
                colors.accent.fill.frame(width: proxy.size.width * 0.1)
            }
        }
        .frame(height: 12)
        .clipShape(shape)
        .overlay { shape.strokeBorder(colors.panel.ink.opacity(0.2)) }
        .accessibilityHidden(true)
    }
}

private struct ShellSettings: View {
    @EnvironmentObject private var store: ShellStore
    @FocusState private var focusedPreset: PalettePreset?
    let variant: PaletteVariant
    let colors: ShellColors

    var body: some View {
        theme
        menuOrder
    }

    private var theme: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("화면 모드").font(.headline)
                Spacer()
                Picker("화면 모드", selection: $store.themeMode) {
                    ForEach(ThemeMode.allCases) { mode in Text(mode.title).tag(mode) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .environment(\.colorScheme, colors.panel.ink == .black ? .light : .dark)
                .frame(width: 222)
            }
            Text(variant == .dark ? "어두운 팔레트" : "밝은 팔레트").font(.headline)
            HStack(spacing: 10) {
                ForEach(PalettePreset.allCases) { preset in
                    presetButton(preset)
                }
            }

            HStack(spacing: 12) {
                ForEach(PaletteRole.allCases) { role in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(role.title).fontWeight(.semibold)
                        Text(role.usage).font(.callout)
                        HStack {
                            ColorPicker(role.title, selection: color(for: role), supportsOpacity: false)
                                .labelsHidden()
                            Text(store.palette(variant).hex(for: role))
                                .font(.system(.body, design: .monospaced))
                                .textSelection(.enabled)
                        }
                        .padding(.top, 3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .panel(colors)
    }

    private func presetButton(_ preset: PalettePreset) -> some View {
        let palette = preset.palette(for: variant)
        let selected = store.palette(variant).matches(palette)
        let shape = RoundedRectangle(cornerRadius: 9)
        return Button {
            store.setPalette(palette)
        } label: {
            VStack(spacing: 6) {
                HStack(spacing: 4) {
                    Text(preset.title).fontWeight(.medium)
                    Spacer(minLength: 0)
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(colors.accent.fill)
                    }
                }
                PaletteStrip(colors: ShellColors(palette))
            }
            .padding(10)
            .foregroundStyle(colors.background.ink)
            .background(colors.background.fill, in: shape)
            .overlay {
                shape.strokeBorder(selected ? colors.accent.fill : colors.background.ink.opacity(0.2),
                                   lineWidth: selected ? 2 : 1)
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .focused($focusedPreset, equals: preset)
        .focusEffectDisabled()
        .overlay {
            if focusedPreset == preset {
                RoundedRectangle(cornerRadius: 12).stroke(colors.panel.ink, lineWidth: 2).padding(-3)
            }
        }
        .accessibilityLabel("\(preset.title) 팔레트")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help("\(preset.title) 팔레트 적용")
    }

    private func color(for role: PaletteRole) -> Binding<Color> {
        Binding {
            Swatch(store.palette(variant).hex(for: role)).fill
        } set: { value in
            if let hex = Swatch.hex(for: value) {
                store.setColor(hex, for: role, in: variant)
            }
        }
    }

    private var menuOrder: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("사이드바 순서").font(.headline).padding(.bottom, 4)
            ForEach(store.menuOrder) { page in
                HStack(spacing: 10) {
                    Label(page.title, systemImage: page.systemImage)
                    Spacer()
                    moveButton(page, by: -1).disabled(page == store.menuOrder.first)
                    moveButton(page, by: 1).disabled(page == store.menuOrder.last)
                }
            }
        }
        .panel(colors)
    }

    private func moveButton(_ page: ShellPage, by offset: Int) -> some View {
        let description = "\(page.title) \(offset < 0 ? "위로" : "아래로") 이동"
        return Button {
            store.moveMenu(page, by: offset)
        } label: {
            Image(systemName: offset < 0 ? "chevron.up" : "chevron.down")
                .frame(width: 32, height: 26)
                .background(colors.panel.ink.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(description)
        .help(description)
    }
}
