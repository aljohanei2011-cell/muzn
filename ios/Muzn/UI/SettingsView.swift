import SwiftUI

/// Alerts you choose, the morning brief, and sources.
struct SettingsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var desk = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("تنبيهات الطقس", isOn: Binding(get: { store.settings.alerts }, set: { on in
                        if on { Task { store.settings.alerts = await Notify.requestPermission() } } else { store.settings.alerts = false }
                    }))
                    if store.settings.alerts {
                        Toggle("مطر قادم", isOn: $store.settings.rain)
                        Toggle("برق", isOn: $store.settings.lightning)
                        if store.settings.lightning {
                            Picker("مسافة تنبيه البرق", selection: $store.settings.lightningAlertKm) {
                                Text("10 كم").tag(10); Text("25 كم").tag(25); Text("50 كم").tag(50)
                            }
                        }
                        Toggle("غبار", isOn: $store.settings.dust)
                        Toggle("صقيع", isOn: $store.settings.frost)
                        Toggle("ضباب", isOn: $store.settings.fog)
                        Toggle("الإنذارات الرسمية (المركز الوطني)", isOn: $store.settings.warnings)
                        Toggle("عاصفة رعدية تتجه نحوي", isOn: $store.settings.stormAlerts)
                        Toggle("هبوط سريع في الضغط", isOn: $store.settings.pressureAlert)
                        Toggle("اتفاق النماذج على المطر غداً", isOn: $store.settings.modelAlerts)
                        Toggle("كل الأماكن المحفوظة (حتى ٥)", isOn: $store.settings.allSaved)
                        Stepper("حرارة من \(Int(store.settings.heat))°", value: $store.settings.heat, in: 35...52, step: 1)
                        Stepper("رياح من \(Int(store.settings.gust)) كم/س", value: $store.settings.gust, in: 30...90, step: 5)
                    }
                } header: { Text("التنبيهات") } footer: {
                    Text((store.settings.allSaved ? "للأماكن المحفوظة (حتى ٥). " : "لموقعك المختار: \(store.selected.name). ") + "يفحص التطبيق التوقع في الخلفية كل نصف ساعة تقريباً حسب ما يسمح به النظام، ولا يكرر التنبيه نفسه في اليوم.")
                }

                Section {
                    Toggle("ملخص الصباح", isOn: Binding(get: { store.settings.brief }, set: { on in
                        if on { Task { store.settings.brief = await Notify.requestPermission() } } else { store.settings.brief = false }
                    }))
                    if store.settings.brief {
                        Picker("الساعة", selection: $store.settings.briefHour) {
                            ForEach(5..<11) { h in Text("\(h):00 ص").tag(h) }
                        }
                    }
                    Toggle("ملخص المساء (طقس الغد)", isOn: Binding(get: { store.settings.evening }, set: { on in
                        if on { Task { store.settings.evening = await Notify.requestPermission() } } else { store.settings.evening = false }
                    }))
                    if store.settings.evening {
                        Picker("الساعة", selection: $store.settings.eveningHour) {
                            ForEach(19..<24) { h in Text("\(h - 12):00 م").tag(h) }
                        }
                    }
                } header: { Text("الملخص اليومي") } footer: {
                    Text("جملة واحدة كل صباح: العظمى والصغرى، والمقارنة بالمعتاد، والمطر والغبار والرياح. وملخص المساء يصف طقس الغد.")
                }

                Section {
                    Toggle("تتبّع المطر والعواصف والبرق على شاشة القفل", isOn: Binding(get: { store.settings.liveRain }, set: { on in
                        store.settings.liveRain = on
                        if on { RainLive.update(store); WxLive.update(store) } else { RainLive.end(); WxLive.endAll() }
                    }))
                    Picker("الطاقة الشمسية: قدرة ألواحك", selection: $store.settings.solarKWp) {
                        Text("لا يوجد").tag(0.0); Text("3 ك.و").tag(3.0); Text("5 ك.و").tag(5.0); Text("10 ك.و").tag(10.0); Text("15 ك.و").tag(15.0)
                    }
                    Picker("المظهر", selection: $store.settings.appearance) {
                        Text("حسب النظام").tag("system"); Text("فاتح فجري").tag("light"); Text("داكن ليلي").tag("dark")
                    }
                    Toggle("سماء متحركة خلف «الآن»", isOn: $store.settings.animatedSky)
                    Toggle("أرقام غربية في التواريخ (123)", isOn: $store.settings.westernDigits)
                    Button { desk = true } label: { Label("وضع الشاشة", systemImage: "rectangle.on.rectangle") }
                } header: { Text("العرض") } footer: {
                    Text("تتبّع المطر: يظهر على شاشة القفل والجزيرة الديناميكية عندما يقترب المطر، ويختفي بعد توقفه. وضع الشاشة: لوحة كبيرة تبقى مضاءة على الجهاز اللوحي أو الهاتف المثبّت.")
                }

                CardsOrderSection()

                Section("المصادر") {
                    row("التوقعات والنماذج", "Open-Meteo")
                    row("الغبار", "Copernicus CAMS")
                    row("الاحتمالات", "ECMWF · AIFS · WeatherNext 2 · GEFS · AIGEFS · ICON · GEM · UKMO")
                    row("المعدلات", "ERA5 منذ 1991")
                    row("المحطات", "aviationweather.gov (METAR)")
                    row("الرادار", "RainViewer")
                    row("الأقمار الصناعية والعواصف", "EUMETSAT (H63 · RDT)")
                    row("الإنذارات", "المركز الوطني للأرصاد · CAP")
                    row("مواقيت الصلاة", "أم القرى (محسوبة على الجهاز)")
                    row("الأعاصير", "GDACS")
                    row("الأسابيع القادمة", "ECMWF الموسمي")
                    row("البحر", "Open-Meteo Marine")
                    row("الأودية", "OpenStreetMap")
                    row("طقس الطريق", "OSRM · OpenStreetMap")
                    row("المد والجزر", "Open-Meteo Marine")
                    row("البرق", "EUMETSAT MTG Lightning Imager")
                    Link("الإنذارات الرسمية: المركز الوطني للأرصاد", destination: URL(string: "https://www.ncm.gov.sa/")!)
                }

                Section {
                    row("الإصدار", Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                } footer: {
                    Text("مُزن تطبيق طقس شخصي. التوقعات للاستئناس، وفي الحالات الخطرة اتبع تعليمات المركز الوطني للأرصاد والدفاع المدني.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(NightBackground())
            .navigationTitle("الإعدادات")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("تم") { dismiss() } } }
            .fullScreenCover(isPresented: $desk) { DeskView(closable: true).environmentObject(store) }
        }
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack { Text(k); Spacer(); Text(v).foregroundStyle(Theme.text2).multilineTextAlignment(.trailing) }
    }
}
