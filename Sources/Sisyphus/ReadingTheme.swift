import SwiftUI
import CoreImage

enum ReadingTheme: String {
    case parchment, dark, sepia, solarized, midnight, highContrast, custom

    static let allCases: [ReadingTheme] = [.parchment, .dark, .sepia, .solarized, .midnight, .highContrast, .custom]

    var name: String {
        switch self {
        case .parchment: "Parchment"
        case .dark: "Dark"
        case .sepia: "Sepia"
        case .solarized: "Solarized"
        case .midnight: "Midnight"
        case .highContrast: "High Contrast"
        case .custom: "Custom"
        }
    }

    var scheme: ColorScheme {
        switch self {
        case .dark, .midnight, .solarized: .dark
        case .highContrast, .custom: Self.customIsDark ? .dark : .light
        default: .light
        }
    }
    var appearance: NSAppearance? {
        NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
    }
    var paper: Color {
        switch self {
        case .parchment: Color(red: 0.94, green: 0.90, blue: 0.82)
        case .dark: Color(red: 0.13, green: 0.15, blue: 0.14)
        case .sepia: Color(red: 0.96, green: 0.91, blue: 0.78)
        case .solarized: Color(red: 0.00, green: 0.17, blue: 0.21)
        case .midnight: Color(red: 0.055, green: 0.075, blue: 0.12)
        case .highContrast: Color(red: 0.05, green: 0.05, blue: 0.05)
        case .custom: Self.customPaper
        }
    }
    var rail: Color {
        switch self {
        case .parchment: Color(red: 0.88, green: 0.84, blue: 0.75)
        case .dark: Color(red: 0.10, green: 0.12, blue: 0.11)
        case .sepia: Color(red: 0.88, green: 0.80, blue: 0.64)
        case .solarized: Color(red: 0.02, green: 0.20, blue: 0.25)
        case .midnight: Color(red: 0.08, green: 0.105, blue: 0.16)
        case .highContrast: Color(red: 0.10, green: 0.10, blue: 0.10)
        case .custom: Color(hex: UserDefaults.standard.string(forKey: "customThemeRail") ?? "#DDD6C1")
        }
    }
    var ink: Color {
        switch self {
        case .parchment: Color(red: 0.16, green: 0.18, blue: 0.15)
        case .dark: Color(red: 0.90, green: 0.89, blue: 0.83)
        case .sepia: Color(red: 0.30, green: 0.23, blue: 0.15)
        case .solarized: Color(red: 0.70, green: 0.71, blue: 0.64)
        case .midnight: Color(red: 0.88, green: 0.90, blue: 0.96)
        case .highContrast: Color(red: 1.00, green: 1.00, blue: 1.00)
        case .custom: Self.customInk
        }
    }
    var accent: Color {
        switch self {
        case .parchment: Color(red: 0.17, green: 0.29, blue: 0.23)
        case .dark: Color(red: 0.66, green: 0.80, blue: 0.68)
        case .sepia: Color(red: 0.55, green: 0.35, blue: 0.20)
        case .solarized: Color(red: 0.16, green: 0.63, blue: 0.82)
        case .midnight: Color(red: 0.45, green: 0.62, blue: 0.90)
        case .highContrast: Color(red: 1.00, green: 0.85, blue: 0.00)
        case .custom: Self.customAccent
        }
    }

    private static var customPaper: Color { Color(hex: UserDefaults.standard.string(forKey: "customThemePaper") ?? "#F4EBCD") }
    private static var customInk: Color { Color(hex: UserDefaults.standard.string(forKey: "customThemeInk") ?? "#292D26") }
    private static var customAccent: Color { Color(hex: UserDefaults.standard.string(forKey: "customThemeAccent") ?? "#4A7560") }
    private static var customIsDark: Bool {
        let hex = UserDefaults.standard.string(forKey: "customThemePaper") ?? "#F4EBCD"
        let value = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")).uppercased()
        guard value.count == 6, let rgb = UInt64(value, radix: 16) else { return false }
        let r = Double((rgb >> 16) & 0xff) / 255
        let g = Double((rgb >> 8) & 0xff) / 255
        let b = Double(rgb & 0xff) / 255
        return (0.2126 * r + 0.7152 * g + 0.0722 * b) < 0.5
    }

    // Apply the transform to PDFKit's composited view so it also covers scanned pages.
    func pdfFilter() -> CIFilter {
        let filter = CIFilter(name: "CIColorMatrix")!
        let dark = self == .dark
        let parchment = self == .parchment
        let scale: [CGFloat]
        let bias: [CGFloat]
        if dark {
            scale = [-0.82, -0.80, -0.72]
            bias = [0.88, 0.87, 0.80]
        } else if parchment {
            scale = [0.94, 0.90, 0.82]
            bias = [0, 0, 0]
        } else {
            let paper = pdfRGB(for: paper), ink = pdfRGB(for: ink)
            scale = [
                CGFloat(paper.0 - ink.0),
                CGFloat(paper.1 - ink.1),
                CGFloat(paper.2 - ink.2)
            ]
            bias = [CGFloat(ink.0), CGFloat(ink.1), CGFloat(ink.2)]
        }
        for (index, key) in ["inputRVector", "inputGVector", "inputBVector"].enumerated() {
            var row = [CGFloat](repeating: 0, count: 4)
            row[index] = CGFloat(scale[index])
            filter.setValue(CIVector(values: row, count: 4), forKey: key)
        }
        if dark || !parchment { filter.setValue(CIVector(x: bias[0], y: bias[1], z: bias[2], w: 0), forKey: "inputBiasVector") }
        return filter
    }

    private func pdfRGB(for color: Color) -> (Double, Double, Double) {
        let ns = NSColor(color).usingColorSpace(.sRGB)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        ns?.getRed(&r, green: &g, blue: &b, alpha: nil)
        return (Double(r), Double(g), Double(b))
    }
}

struct ThemeButton: View {
    @Binding var theme: ReadingTheme
    @AppStorage("customThemePaper") private var customPaper = "#F4EBCD"
    @AppStorage("customThemeRail") private var customRail = "#DDD6C1"
    @AppStorage("customThemeInk") private var customInk = "#292D26"
    @AppStorage("customThemeAccent") private var customAccent = "#4A7560"

    var body: some View {
        Menu {
            Picker("Reading theme", selection: $theme) {
                ForEach(ReadingTheme.allCases, id: \.self) { item in
                    Text(item.name).tag(item)
                }
            }
            Divider()
            ColorPicker("Page color", selection: colorBinding(for: $customPaper, fallback: "#F4EBCD"))
            ColorPicker("Sidebar color", selection: colorBinding(for: $customRail, fallback: "#DDD6C1"))
            ColorPicker("Text color", selection: colorBinding(for: $customInk, fallback: "#292D26"))
            ColorPicker("Accent color", selection: colorBinding(for: $customAccent, fallback: "#4A7560"))
        } label: {
            Label(theme.name, systemImage: theme.scheme == .dark ? "moon.circle" : "paintpalette")
        }
        .help("Choose reading theme")
        .accessibilityLabel("Reading theme: \(theme.name)")
    }

    private func colorBinding(for stored: Binding<String>, fallback: String) -> Binding<Color> {
        Binding(
            get: { Color(hex: stored.wrappedValue.isEmpty ? fallback : stored.wrappedValue) },
            set: { stored.wrappedValue = $0.hex() }
        )
    }
}

private extension Color {
    init(hex: String) {
        let value = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")).uppercased()
        let digits = value.count == 6 ? value : "000000"
        var rgb: UInt64 = 0
        Scanner(string: digits).scanHexInt64(&rgb)
        self.init(
            red: Double((rgb >> 16) & 0xff) / 255,
            green: Double((rgb >> 8) & 0xff) / 255,
            blue: Double(rgb & 0xff) / 255
        )
    }

    func hex() -> String {
        let ns = NSColor(self).usingColorSpace(.sRGB)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        ns?.getRed(&r, green: &g, blue: &b, alpha: nil)
        return String(format: "#%02X%02X%02X", Int(round(r * 255)), Int(round(g * 255)), Int(round(b * 255)))
    }
}
