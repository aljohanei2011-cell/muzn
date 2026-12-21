import SwiftUI

/// The cards of «الآن», their names, default order, and the user's order and hidden set (Muzn 1.4).
enum NowCards {
    static let all: [(key: String, name: String)] = [
        ("warnings", "الإنذارات الرسمية"), ("hero", "البطاقة الرئيسية"), ("summary", "أبرز اليوم"), ("barr", "قرار البر اليوم"), ("confidence", "شريط ثقة النماذج"), ("prayer", "مواقيت الصلاة"), ("storm", "عاصفة تتجه نحوك"),
        ("lightning", "البرق القريب"), ("rain", "تتبّع المطر"), ("tools", "طقس الطريق وموعدي"), ("hourly", "الساعات"), ("rainwind", "المطر والرياح"), ("tiles", "التفاصيل"),
        ("wadis", "الأودية"), ("activities", "الأنشطة"), ("best", "أفضل وقت للخروج"), ("garden", "الحديقة"), ("solar", "الطاقة الشمسية"), ("station", "أقرب محطة رصد"), ("cyclones", "الأعاصير"),
        ("sea", "البحر"), ("tide", "المد والجزر"), ("odds", "الاحتمالات"), ("days", "١٠ أيام"), ("weeks", "الأسابيع القادمة"),
        ("air", "جودة الهواء"), ("yanbuSea", "بحر ينبع"), ("roadYM", "طريق ينبع والمدينة"), ("season", "التاريخ والموسم"), ("moon", "القمر والشمس"), ("facts", "دقة توقعنا والأرقام القياسية"), ("models", "النماذج"),
    ]
    private static var keys: [String] { all.map(\.key) }
    static func name(_ k: String) -> String { all.first { $0.key == k }?.name ?? k }

    /// Saved order first (known keys only), then any card added in a later version at its default place.
    static func ordered(_ saved: [String]) -> [String] {
        var out: [String] = []
        for k in saved where keys.contains(k) && !out.contains(k) { out.append(k) }
        for (i, k) in keys.enumerated() where !out.contains(k) { out.insert(k, at: min(i, out.count)) }
        return out
    }

    static func visible(_ s: Settings) -> [String] { ordered(s.cardOrder).filter { !s.hiddenCards.contains($0) } }

    static func move(_ s: inout Settings, _ k: String, by: Int) {
        var o = ordered(s.cardOrder)
        guard let i = o.firstIndex(of: k), o.indices.contains(i + by) else { return }
        o.remove(at: i); o.insert(k, at: i + by)
        s.cardOrder = o
    }
}

/// Settings section: move cards up or down and show or hide them.
struct CardsOrderSection: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let order = NowCards.ordered(store.settings.cardOrder)
        Section {
            ForEach(Array(order.enumerated()), id: \.element) { i, k in
                HStack(spacing: 10) {
                    Text(NowCards.name(k)).foregroundStyle(store.settings.hiddenCards.contains(k) ? Theme.text2 : Theme.text)
                    Spacer()
                    Button { NowCards.move(&store.settings, k, by: -1) } label: { Image(systemName: "chevron.up") }
                        .buttonStyle(.borderless).disabled(i == 0).accessibilityLabel("نقل \(NowCards.name(k)) للأعلى")
                    Button { NowCards.move(&store.settings, k, by: 1) } label: { Image(systemName: "chevron.down") }
                        .buttonStyle(.borderless).disabled(i == order.count - 1).accessibilityLabel("نقل \(NowCards.name(k)) للأسفل")
                    if k != "hero" {
                        Toggle("", isOn: Binding(get: { !store.settings.hiddenCards.contains(k) }, set: { on in
                            if on { store.settings.hiddenCards.removeAll { $0 == k } } else if !store.settings.hiddenCards.contains(k) { store.settings.hiddenCards.append(k) }
                        })).labelsHidden().accessibilityLabel("إظهار \(NowCards.name(k))")
                    }
                }
            }
            Button("الترتيب الافتراضي") { store.settings.cardOrder = []; store.settings.hiddenCards = [] }
            Button("اختيار الاهتمامات من جديد") { store.settings.onboarded = false }
        } header: { Text("بطاقات «الآن»") } footer: { Text("رتّب البطاقات بالسهمين، وأخفِ ما لا تحتاجه.") }
        Section {
            Toggle("شاشة مركّزة", isOn: $store.settings.focusHome)
            Toggle("ترتيب ذكي حسب الحالة", isOn: $store.settings.smartOrder)
        } footer: { Text("المركّزة تعرض الأساسيات وتضع باقي البطاقات تحت «المزيد». الذكي يرفع بطاقة المطر أو العاصفة أو الحر إلى الأعلى حين تحدث.") }
    }
}
