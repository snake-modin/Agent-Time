import AppKit
import SwiftUI

enum TimerTheme: String, CaseIterable, Identifiable {
    case cyberpunk
    case minimalWhite
    case graphite
    case warmPaper
    case deepSea
    case lavenderMist

    var id: Self { self }

    var name: String {
        switch self {
        case .cyberpunk: return "赛博朋克"
        case .minimalWhite: return "简约白"
        case .graphite: return "石墨黑"
        case .warmPaper: return "暖纸"
        case .deepSea: return "深海蓝"
        case .lavenderMist: return "雾紫"
        }
    }

    var colorScheme: ColorScheme {
        switch self {
        case .cyberpunk, .graphite, .deepSea: return .dark
        case .minimalWhite, .warmPaper, .lavenderMist: return .light
        }
    }

    var appearance: NSAppearance? {
        NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
    }

    var palette: TimerPalette {
        switch self {
        case .cyberpunk: return .cyberpunk
        case .minimalWhite: return .minimalWhite
        case .graphite: return .graphite
        case .warmPaper: return .warmPaper
        case .deepSea: return .deepSea
        case .lavenderMist: return .lavenderMist
        }
    }

    var readoutStyle: TimerReadoutStyle {
        let palette = self.palette
        let outline = palette.overlay.opacity(0.13)
        switch self {
        case .cyberpunk:
            let cyan = Color(rgb: 0xA6FFF2)
            let violet = Color(rgb: 0xDEB5FF)
            return TimerReadoutStyle(
                background: [Color(rgb: 0x09181C), Color(rgb: 0x140B21)],
                outline: [cyan.opacity(0.62), violet.opacity(0.65)], text: cyan, seconds: violet,
                corner: .cut, glowOpacity: 0.45
            )
        case .minimalWhite:
            return TimerReadoutStyle(background: [.white, .white], outline: [outline, outline],
                                     text: palette.text)
        case .graphite:
            return TimerReadoutStyle(background: [palette.panelTop, palette.panelBottom],
                                     outline: [outline, outline], text: palette.text, corner: .rounded(8))
        case .warmPaper:
            return TimerReadoutStyle(
                background: [palette.panelTop, palette.panelBottom],
                outline: [Color(rgb: 0xDFC8B0), Color(rgb: 0xCBA98E)],
                text: palette.text, seconds: palette.accent, fontDesign: .serif, corner: .rounded(7)
            )
        case .deepSea:
            return TimerReadoutStyle(
                background: [Color(rgb: 0x12354B), palette.panelBottom],
                outline: [Color(rgb: 0x417D98), Color(rgb: 0x244E68)],
                text: palette.text, seconds: palette.accent, corner: .rounded(11)
            )
        case .lavenderMist:
            return TimerReadoutStyle(
                background: [palette.panelTop, palette.panelBottom],
                outline: [Color(rgb: 0xE0CEE9), Color(rgb: 0xCBBAE3)],
                text: palette.text, seconds: palette.accent, fontDesign: .rounded, corner: .rounded(13)
            )
        }
    }
}

struct TimerReadoutStyle {
    enum Corner {
        case rounded(CGFloat)
        case cut
    }

    let background: [Color]
    let outline: [Color]
    let text: Color
    var seconds: Color? = nil
    var fontDesign: Font.Design = .monospaced
    var corner: Corner = .rounded(10)
    var glowOpacity = 0.0
}

struct TimerPalette {
    let text: Color
    let muted: Color
    let accent: Color
    let panelTop: Color
    let panelBottom: Color
    let settingsBackground: Color
    let overlay: Color

    static let cyberpunk = Self(
        text: Color(red: 0.93, green: 0.955, blue: 0.988),
        muted: Color(red: 0.64, green: 0.69, blue: 0.77),
        accent: Color(red: 0.49, green: 0.90, blue: 0.79),
        panelTop: Color(red: 0.115, green: 0.139, blue: 0.182),
        panelBottom: Color(red: 0.070, green: 0.086, blue: 0.118),
        settingsBackground: Color(red: 0.09, green: 0.11, blue: 0.15),
        overlay: .white
    )

    static let minimalWhite = Self(
        text: Color(red: 0.15, green: 0.17, blue: 0.20),
        muted: Color(red: 0.35, green: 0.39, blue: 0.44),
        accent: Color(red: 0.17, green: 0.36, blue: 0.54),
        panelTop: .white,
        panelBottom: Color(red: 0.98, green: 0.985, blue: 0.99),
        settingsBackground: .white,
        overlay: .black
    )

    static let graphite = Self(
        text: Color(rgb: 0xF0F0F0),
        muted: Color(rgb: 0xA7A7A7),
        accent: Color(rgb: 0xC7CBD0),
        panelTop: Color(rgb: 0x303030),
        panelBottom: Color(rgb: 0x191919),
        settingsBackground: Color(rgb: 0x222222),
        overlay: .white
    )

    static let warmPaper = Self(
        text: Color(rgb: 0x3C2B22),
        muted: Color(rgb: 0x70584B),
        accent: Color(rgb: 0x954D35),
        panelTop: Color(rgb: 0xFFF5E8),
        panelBottom: Color(rgb: 0xF1DFCC),
        settingsBackground: Color(rgb: 0xFDF1E4),
        overlay: Color(rgb: 0x58341E)
    )

    static let deepSea = Self(
        text: Color(rgb: 0xEDF8FF),
        muted: Color(rgb: 0xA4C1D2),
        accent: Color(rgb: 0x84D9EB),
        panelTop: Color(rgb: 0x17334C),
        panelBottom: Color(rgb: 0x0B2035),
        settingsBackground: Color(rgb: 0x10283E),
        overlay: Color(rgb: 0xD5F3FF)
    )

    static let lavenderMist = Self(
        text: Color(rgb: 0x332744),
        muted: Color(rgb: 0x655575),
        accent: Color(rgb: 0x714C92),
        panelTop: Color(rgb: 0xFCF5FF),
        panelBottom: Color(rgb: 0xEBE1F7),
        settingsBackground: Color(rgb: 0xF7F0FC),
        overlay: Color(rgb: 0x402758)
    )
}

private extension Color {
    init(rgb: UInt32) {
        self.init(red: Double((rgb >> 16) & 0xFF) / 255,
                  green: Double((rgb >> 8) & 0xFF) / 255,
                  blue: Double(rgb & 0xFF) / 255)
    }
}
