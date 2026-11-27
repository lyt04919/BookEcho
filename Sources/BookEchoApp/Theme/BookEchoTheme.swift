import SwiftUI
import AppKit

/// 应用主题模式
public enum ThemeMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "纸质浅色"
        case .dark: return "夜间深色"
        }
    }

    public var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// BookEcho 纸质书卷美学色彩与排版规范
public enum BookEchoTheme {
    public static func paperBg(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#141413") : Color(hex: "#FAF7F2")
    }

    public static func sidebarBg(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#1C1C1A") : Color(hex: "#F3EFE6")
    }

    public static func cardBg(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#222220") : Color(hex: "#FFFFFF")
    }

    public static func drawerBg(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#191917") : Color(hex: "#F6F2E9")
    }

    public static func border(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#302F2C") : Color(hex: "#E6E1D6")
    }

    public static func textPrimary(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#EAE6DF") : Color(hex: "#1E1D1A")
    }

    public static func textMuted(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#9A958C") : Color(hex: "#6E6A63")
    }

    public static func accent(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#D97757") : Color(hex: "#B85D3B")
    }

    /// 衬线引用字体（优先使用 macOS 原生 Songti SC）
    public static func quoteFont(size: CGFloat = 15.5) -> Font {
        .custom("Songti SC", size: size)
    }
}

public extension Color {
    /// 从 `#RRGGBB` 十六进制字符串构造 SwiftUI `Color`
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
    }

    /// 转换为 `#RRGGBB` 十六进制字符串（基于 sRGB 色彩空间）
    func toHexString() -> String? {
        guard let rgb = NSColor(self).usingColorSpace(.sRGB) else { return nil }
        let r = Int((rgb.redComponent * 255.0).rounded())
        let g = Int((rgb.greenComponent * 255.0).rounded())
        let b = Int((rgb.blueComponent * 255.0).rounded())
        return String(format: "#%02X%02X%02X", max(0, min(255, r)), max(0, min(255, g)), max(0, min(255, b)))
    }
}
