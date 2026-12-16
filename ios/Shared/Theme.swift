import SwiftUI
import UIKit

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}

/// Muzn's colours: light cards on a soft grey ground, one dark hero card, indigo accent, rain blue.
/// Every colour has a dark-mode twin.
enum Theme {
    static func dyn(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
    static func fixed(_ hex: UInt32) -> Color { Color(UIColor(hex: hex)) }

    static let bg = dyn(0xF3F4F8, 0x0E1015)
    static let card = dyn(0xFFFFFF, 0x1A1D25)
    static let card2 = dyn(0xF0F1F5, 0x252935)
    static let line = dyn(0xE3E5EC, 0x2E3340)
    static let text = dyn(0x0F1222, 0xF2F4F8)
    static let text2 = dyn(0x5B6170, 0xA7ADBC)
    static let hero = dyn(0x111318, 0x262A35)
    static let heroText2 = fixed(0xA7ADBC)
    static let accent = fixed(0x5146E5)
    static let accentText = dyn(0x4338CA, 0xA5A0FF)
    static let accentSoft = dyn(0xEEEDFD, 0x2A2850)
    static let rain = fixed(0x7CC9E8)
    static let rainDeep = dyn(0x0B6A93, 0x7CC9E8)
    static let rainSoft = dyn(0xE0F2FE, 0x16303D)
    static let cyan = fixed(0x4FB3DC)
    static let amber = fixed(0xF5B53D)
    static let gold = fixed(0xE8C46A)
    static let dust = fixed(0xC2852B)
    static let green = dyn(0x15803D, 0x6FD39A)
    static let orange = dyn(0xB45309, 0xF5B53D)
    static let red = fixed(0xE5484D)
    static let empty = dyn(0xE3E5EC, 0x2E3340)

    // MARK: - Tactical & Context-Aware Palette (Muzn 2.1 Visual Upgrade)
    static let heroClear = fixed(0x0F172A)      // Deep tactical slate for clear sky
    static let heroRain = fixed(0x0B253A)       // Deep storm navy for rain/storms
    static let heroDust = fixed(0x2D1E12)       // Warm desert bronze for dust/haze
    static let heroAlert = fixed(0x2B1114)      // Critical crimson slate for severe warnings
    
    static let wadiSafe = dyn(0x15803D, 0x4ADE80)
    static let wadiWatch = dyn(0xD97706, 0xFBBF24)
    static let wadiFlow = dyn(0xEA580C, 0xFB923C)
    static let wadiFlood = fixed(0xEF4444)
    
    static func heroBackground(precip: Double, dusty: Bool, hasWarning: Bool) -> Color {
        if hasWarning { return heroAlert }
        if precip > 0.1 { return heroRain }
        if dusty { return heroDust }
        return heroClear
    }

    /// «سماء حية» gradient for hero + widget, by condition (Apple Weather / CARROT style:
    /// the surface itself tells the weather before any number is read).
    static func skyGradient(code: Int, isDay: Bool, dusty: Bool = false, hasWarning: Bool = false) -> LinearGradient {
        let colors: [UInt32]
        if hasWarning {
            colors = [0x2B1114, 0x3D1620, 0x1B1035]                    // official warning
        } else if dusty && !(51...67).contains(code) && !(80...82).contains(code) && code < 95 {
            colors = [0x2D1E12, 0x4A3018, 0x1E1509]                    // dust bronze
        } else { switch code {
        case 95...99: colors = [0x1B1035, 0x2B1114, 0x0B253A]          // storm
        case 51...67, 80...82: colors = [0x0B253A, 0x0E3A55, 0x123B2E] // rain
        case 71...77, 85, 86: colors = [0x274B63, 0x3D6E8F, 0x1B2A3D]  // snow
        case 45, 48: colors = [0x2A2E38, 0x3A3F4C, 0x1A1D25]           // fog
        case 0, 1: colors = isDay ? [0x0B3D66, 0x14608F, 0x7A4A12]     // clear day
                                   : [0x070B1E, 0x101A3D, 0x1B1035]     // clear night
        default: colors = isDay ? [0x14324D, 0x1E4A66, 0x2A2850]
                                : [0x0E1015, 0x1A1D2E, 0x101A3D]
        }
        }
        return LinearGradient(colors: colors.map { fixed($0) },
                              startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}


extension View {
    /// White rounded card.
    func card(padding: CGFloat = 16, radius: CGFloat = 26, border: Color? = nil) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card.opacity(0.92), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(border ?? Theme.line.opacity(0.6), lineWidth: border != nil ? 1.5 : 0.8)
            )
            .shadow(color: .black.opacity(0.06), radius: 14, y: 6)
    }

    /// Dark glass card matching the 2.5 rainy-night sky (2.5.1).
    func darkCard(padding: CGFloat = 16, radius: CGFloat = 26) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(.white.opacity(0.14), lineWidth: 1)
            )
    }
}

enum Fmt {
    static func t(_ v: Double) -> String { "\(Int(v.rounded()))°" }
    /// Arabic, with Western digits (123) when the user chose them (1.5).
    static var arabicLocale: Locale { Locale(identifier: UserDefaults.standard.bool(forKey: "westernDigits") ? "ar-u-nu-latn" : "ar") }

    /// "١٥ جمادى الآخرة" (Umm al-Qura day and month, for the 10-day list).
    static func hijriShort(_ d: Date) -> String {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .islamicUmmAlQura); f.locale = arabicLocale; f.dateFormat = "d MMMM"
        return f.string(from: d)
    }

    /// "١٤ جمادى الآخرة ١٤٤٨ هـ" (Umm al-Qura, the official Saudi calendar).
    static func hijri(_ d: Date) -> String {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .islamicUmmAlQura); f.locale = arabicLocale; f.dateFormat = "d MMMM y"
        return f.string(from: d) + " هـ"
    }

    /// "الثلاثاء ٢٤ نوفمبر".
    static func longDate(_ d: Date) -> String {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = arabicLocale; f.dateFormat = "EEEE d MMMM"
        return f.string(from: d)
    }

    static func hour(_ d: Date) -> String {
        let h = Calendar.current.component(.hour, from: d)
        let h12 = h % 12 == 0 ? 12 : h % 12
        return "\(h12) \(h < 12 ? "ص" : "م")"
    }

    static func clock(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        let h = c.hour ?? 0, m = c.minute ?? 0
        let h12 = h % 12 == 0 ? 12 : h % 12
        return String(format: "%d:%02d", h12, m) + (h < 12 ? " ص" : " م")
    }

    static func weekday(_ d: Date) -> String {
        if Calendar.current.isDateInToday(d) { return "اليوم" }
        if Calendar.current.isDateInTomorrow(d) { return "غداً" }
        let f = DateFormatter(); f.locale = arabicLocale; f.dateFormat = "EEEE"
        return f.string(from: d)
    }

    static func ago(_ d: Date) -> String {
        let m = Int(Date().timeIntervalSince(d) / 60)
        if m < 2 { return "الآن" }
        if m < 60 { return "قبل \(m) دقيقة" }
        let h = m / 60
        return h == 1 ? "قبل ساعة" : h == 2 ? "قبل ساعتين" : "قبل \(h) ساعات"
    }

    static func dir(_ deg: Double) -> String {
        let names = ["شمالية", "شمالية شرقية", "شرقية", "جنوبية شرقية", "جنوبية", "جنوبية غربية", "غربية", "شمالية غربية"]
        return names[Int(((deg.truncatingRemainder(dividingBy: 360) + 360 + 22.5) / 45)) % 8]
    }

    static func condition(_ code: Int) -> String {
        switch code {
        case 0: return "صافٍ"
        case 1: return "صافٍ غالباً"
        case 2: return "غائم جزئياً"
        case 3: return "غائم"
        case 45, 48: return "ضباب"
        case 51, 53, 55, 56, 57: return "رذاذ"
        case 61, 80: return "مطر خفيف"
        case 63, 81: return "مطر"
        case 65, 82: return "مطر غزير"
        case 66, 67: return "مطر متجمد"
        case 71, 73, 75, 77, 85, 86: return "ثلج"
        case 95: return "عاصفة رعدية"
        case 96, 99: return "عاصفة رعدية مع بَرَد"
        default: return "—"
        }
    }
}


// MARK: Dynamic Type (2.2): every app text follows the system text size, large titles scale less.

private struct ScaledFont: ViewModifier {
    @ScaledMetric private var size: CGFloat
    private let weight: Font.Weight
    init(size: CGFloat, weight: Font.Weight) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: size >= 28 ? .largeTitle : size >= 17 ? .title3 : .body)
        self.weight = weight
    }
    func body(content: Content) -> some View { content.font(.system(size: size, weight: weight)) }
}

extension View {
    /// Same as `.font(.system(size:weight:))` but grows and shrinks with the system text size.
    func mFont(_ size: CGFloat, _ weight: Font.Weight = .regular) -> some View { modifier(ScaledFont(size: size, weight: weight)) }
}
