import SwiftUI
import UIKit

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}

/// Muzn's colours: light cards on a soft grey ground, one dark hero card, sky-blue accent, rain blue.
/// Every colour has a dark-mode twin.
enum Theme {
    static func dyn(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
    static func fixed(_ hex: UInt32) -> Color { Color(UIColor(hex: hex)) }

    static let bg = dyn(0xF6E8D8, 0x070D1F)
    static let card = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.10, green: 0.22, blue: 0.42, alpha: 0.30)
                                                                      : UIColor(white: 1, alpha: 0.62) })
    static let card2 = dyn(0xFFFFFF, 0xFFFFFF).opacity(0.35)
    static let line = dyn(0xC9B79C, 0x33506E)
    static let text = dyn(0x1D2A3A, 0xF2F4F8)
    static let text2 = dyn(0x3D4E63, 0xA7C4DE)
    static let hero = fixed(0x0B1B33)
    static let heroText2 = fixed(0xA7ADBC)
    static let accent = fixed(0x1B74C4)
    static let accentText = dyn(0x0F5F9E, 0x8CCBFF)
    static let accentSoft = dyn(0xDCEBFA, 0x16375C)
    /// Controls (switches, links) on dark or light pages.
    static let tint = dyn(0x1B74C4, 0x4FA8EE)
    static let rain = dyn(0x0F5F85, 0x7CC9E8)
    static let rainDeep = dyn(0x0C5478, 0x7CC9E8)
    static let rainSoft = dyn(0xDCEFF8, 0x16324A)
    static let cyan = dyn(0x0C4F70, 0x74CBEE)
    static let amber = dyn(0x8A5A00, 0xF5B53D)
    static let gold = dyn(0x7A5A08, 0xE8C46A)
    static let dust = dyn(0x8A5A10, 0xC2852B)
    static let green = dyn(0x14663A, 0x6FD39A)
    static let orange = dyn(0x8A5A00, 0xF5B53D)
    static let red = dyn(0xB4232A, 0xE5484D)
    static let empty = fixed(0x33506E)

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
    /// 2.8: every card on every page is the exact 2.7 glass.
    func card(padding: CGFloat = 16, radius: CGFloat = 26, border: Color? = nil) -> some View {
        self.padding(padding).frame(maxWidth: .infinity, alignment: .leading).exactGlass(radius: radius, gold: border != nil)
    }

    func darkCard(padding: CGFloat = 16, radius: CGFloat = 26) -> some View {
        self.padding(padding).frame(maxWidth: .infinity, alignment: .leading).exactGlass(radius: radius)
    }

    /// 2.7 exact glass from the approved image: barely-there navy tint over the
    /// photo, a diagonal sheen falling from the top-leading corner, a hairline
    /// border brightest at the top and fading down, an inner top highlight and
    /// a deep soft shadow. `gold` swaps the border/sheen tint for the decision bar.
    func exactGlass(radius: CGFloat = 26, gold: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let tint: Color = gold ? Theme.gold : Theme.dyn(0xFFFFFF, 0xFFFFFF)
        return self
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial.opacity(0.55))
                    shape.fill(LinearGradient(
                        colors: [Theme.dyn(0xFFFFFF, 0x1A385F).opacity(0.62),
                                 Theme.dyn(0xFFF7EA, 0x08142E).opacity(0.66)],
                        startPoint: .top, endPoint: .bottom))
                    shape.fill(LinearGradient(
                        colors: [tint.opacity(gold ? 0.16 : 0.20), tint.opacity(0.05), .clear],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                }
            }
            .overlay {
                shape.stroke(LinearGradient(
                    colors: [tint.opacity(gold ? 0.85 : 0.55), tint.opacity(0.22), tint.opacity(0.08)],
                    startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
            .overlay(alignment: .top) {
                Capsule().fill(LinearGradient(colors: [.clear, .white.opacity(0.55), .clear],
                                              startPoint: .leading, endPoint: .trailing))
                    .frame(height: 1).padding(.horizontal, radius)
                    .offset(y: 0.5).clipShape(shape)
            }
            .shadow(color: Theme.dyn(0xB98A4A, 0x000000).opacity(0.28), radius: 18, y: 10)
            .shadow(color: Color(red: 0.05, green: 0.15, blue: 0.35).opacity(0.35), radius: 6, y: 2)
    }

    /// Exact glass circle for the header buttons in the approved image.
    func exactGlassCircle() -> some View {
        self.background {
                ZStack {
                    Circle().fill(.ultraThinMaterial.opacity(0.55))
                    Circle().fill(LinearGradient(
                        colors: [Color.white.opacity(0.22), Color.white.opacity(0.04), .clear],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                }
            }
            .overlay(Circle().stroke(LinearGradient(
                colors: [Theme.dyn(0xFFFFFF, 0xFFFFFF).opacity(0.75), Theme.dyn(0xC9B79C, 0xFFFFFF).opacity(0.25)],
                startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .shadow(color: .black.opacity(0.40), radius: 10, y: 5)
    }
}

/// 2.8: the approved 2.7 night photo behind every page, with a navy veil
/// so glass cards and white IBM Plex text stay readable.
struct NightBackground: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            Theme.bg
            if scheme == .light {
                // 3.2: real dawn photo asset, never the night image under light cards.
                if let url = [nil, "Resources"].compactMap({ Bundle.main.url(forResource: "muzn-dawn-bg", withExtension: "jpg", subdirectory: $0) }).first,
                   let img = UIImage(contentsOfFile: url.path) {
                    Image(uiImage: img).resizable().scaledToFill()
                } else {
                    LinearGradient(colors: [Theme.fixed(0xDCEFF8), Theme.fixed(0xFDEBD2), Theme.fixed(0xF9D9C4)],
                                   startPoint: .top, endPoint: .bottom)
                }
                LinearGradient(colors: [Color.white.opacity(0.30), Color.white.opacity(0.12)],
                               startPoint: .top, endPoint: .bottom)
            }
            if scheme == .dark, let url = [nil, "Resources", "Resources/Fonts", "Fonts"].compactMap({ Bundle.main.url(forResource: "muzn-night-bg", withExtension: "jpg", subdirectory: $0) }).first,
               let img = UIImage(contentsOfFile: url.path) {
                Image(uiImage: img).resizable().scaledToFill()
            }
            if scheme == .dark {
                LinearGradient(colors: [Color(red: 0.02, green: 0.05, blue: 0.14).opacity(0.55),
                                        Color(red: 0.02, green: 0.05, blue: 0.14).opacity(0.78)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
        .ignoresSafeArea()
    }
}

/// 3.4: times follow the selected place's own clock; the phone's clock is used for trips, appointments and notifications.
enum Zone {
    static var place: TimeZone = .current
    static var cal: Calendar { var c = Calendar.current; c.timeZone = place; return c }
    static var isAway: Bool { let n = Date(); return place.secondsFromGMT(for: n) != TimeZone.current.secondsFromGMT(for: n) }
}

struct ZoneFmt {
    let cal: Calendar

    func hour(_ d: Date) -> String {
        let h = cal.component(.hour, from: d)
        let h12 = h % 12 == 0 ? 12 : h % 12
        return "\(h12) \(h < 12 ? "ص" : "م")"
    }

    func clock(_ d: Date) -> String {
        let c = cal.dateComponents([.hour, .minute], from: d)
        let h = c.hour ?? 0, m = c.minute ?? 0
        let h12 = h % 12 == 0 ? 12 : h % 12
        return String(format: "%d:%02d", h12, m) + (h < 12 ? " ص" : " م")
    }

    func weekday(_ d: Date) -> String {
        if cal.isDateInToday(d) { return "اليوم" }
        if cal.isDateInTomorrow(d) { return "غداً" }
        let f = DateFormatter(); f.locale = Fmt.arabicLocale; f.timeZone = cal.timeZone; f.dateFormat = "EEEE"
        return f.string(from: d)
    }
}

enum Fmt {
    /// Same formats on the phone's own clock.
    static var dev: ZoneFmt { ZoneFmt(cal: .current) }
    static func t(_ v: Double) -> String { "\(Int(v.rounded()))°" }
    /// Arabic, with Western digits (123) when the user chose them (1.5).
    static var arabicLocale: Locale { Locale(identifier: UserDefaults.standard.bool(forKey: "westernDigits") ? "ar-u-nu-latn" : "ar") }

    /// "١٥ جمادى الآخرة" (Umm al-Qura day and month, for the 10-day list).
    static func hijriShort(_ d: Date) -> String {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .islamicUmmAlQura); f.locale = arabicLocale; f.timeZone = Zone.place; f.dateFormat = "d MMMM"
        return f.string(from: d)
    }

    /// "١٤ جمادى الآخرة ١٤٤٨ هـ" (Umm al-Qura, the official Saudi calendar).
    static func hijri(_ d: Date) -> String {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .islamicUmmAlQura); f.locale = arabicLocale; f.timeZone = Zone.place; f.dateFormat = "d MMMM y"
        return f.string(from: d) + " هـ"
    }

    /// "الثلاثاء ٢٤ نوفمبر".
    static func longDate(_ d: Date) -> String {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = arabicLocale; f.timeZone = Zone.place; f.dateFormat = "EEEE d MMMM"
        return f.string(from: d)
    }

    static func hour(_ d: Date) -> String { ZoneFmt(cal: Zone.cal).hour(d) }
    static func clock(_ d: Date) -> String { ZoneFmt(cal: Zone.cal).clock(d) }
    static func weekday(_ d: Date) -> String { ZoneFmt(cal: Zone.cal).weekday(d) }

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
    func body(content: Content) -> some View {
        // 2.7: IBM Plex Sans Arabic (bundled, OFL) exactly as the approved image;
        // falls back to the system font until the files are uploaded to the repo.
        let name: String
        switch weight {
        case .bold, .heavy, .black: name = "IBMPlexSansArabic-Bold"
        case .semibold: name = "IBMPlexSansArabic-SemiBold"
        case .medium: name = "IBMPlexSansArabic-Medium"
        case .light, .thin, .ultraLight: name = "IBMPlexSansArabic-Light"
        default: name = "IBMPlexSansArabic-Regular"
        }
        return content.font(.custom(name, size: size))
    }
}

extension View {
    /// Same as `.font(.system(size:weight:))` but grows and shrinks with the system text size.
    func mFont(_ size: CGFloat, _ weight: Font.Weight = .regular) -> some View { modifier(ScaledFont(size: size, weight: weight)) }
}

/// 2.9: thin line feature icon inside the same exact glass circle (cyan/gold).
struct FeatureIcon: View {
    let system: String
    var gold = false
    var size: CGFloat = 44
    var body: some View {
        Image(systemName: system)
            .font(.system(size: size * 0.42, weight: .light))
            .foregroundStyle(gold ? Theme.gold : Theme.cyan)
            .frame(width: size, height: size)
            .exactGlassCircle()
            .accessibilityHidden(true)
    }
    /// Icon for a card title, by keyword; nil keeps the plain title.
    static func symbol(for title: String) -> String? {
        let map: [(String, String)] = [("مطر", "cloud.rain"), ("رياح", "wind"), ("رطوبة", "humidity"),
            ("صلاة", "moon.stars"), ("رادار", "dot.radiowaves.left.and.right"), ("نموذج", "chart.bar"),
            ("نماذج", "chart.bar"), ("قمر", "moon"), ("شروق", "sunrise"), ("غروب", "sunset"),
            ("برق", "bolt"), ("بَرَد", "cloud.hail"), ("برد", "cloud.hail"), ("ضغط", "gauge"),
            ("رؤية", "eye"), ("غبار", "aqi.medium"), ("بحر", "water.waves"), ("طريق", "road.lanes"),
            ("حرارة", "thermometer.medium"), ("شمس", "sun.max"), ("مدينة", "mappin"), ("مدن", "mappin")]
        return map.first { title.contains($0.0) }?.1
    }
}
