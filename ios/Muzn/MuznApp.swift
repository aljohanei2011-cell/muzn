import SwiftUI
import CoreText

@main
struct MuznApp: App {
    @StateObject private var store = Store()
    @Environment(\.scenePhase) private var phase

    init() {
        Notify.register()
        // 2.7: register bundled IBM Plex Sans Arabic wherever XcodeGen put it.
        for name in ["IBMPlexSansArabic-Light", "IBMPlexSansArabic-Regular", "IBMPlexSansArabic-Medium",
                     "IBMPlexSansArabic-SemiBold", "IBMPlexSansArabic-Bold"] {
            for sub in [nil, "Resources", "Resources/Fonts", "Fonts"] as [String?] {
                if let url = Bundle.main.url(forResource: name, withExtension: "ttf", subdirectory: sub) {
                    CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
                    break
                }
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: store.settings.westernDigits ? "ar-u-nu-latn" : "ar"))
                .tint(Theme.tint)
                .preferredColorScheme(store.settings.appearance == "light" ? .light : store.settings.appearance == "dark" ? .dark : nil)
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .task {
                    store.locate()
                    await store.refresh(force: false)
                }
        }
        .onChange(of: phase) { _, p in
            if p == .active { Task { await store.refresh(force: false) } }
            if p == .background { Notify.schedule() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: Store
    @Environment(\.horizontalSizeClass) private var size
    @State private var tab = UserDefaults.standard.integer(forKey: "startTab")

    var body: some View {
        if size == .regular { TabletView() } else { phone }
    }

    private var phone: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch tab {
                case 0: NowView(tab: $tab)
                case 1: MapScreen()
                case 2: RainView()
                default: CitiesView(tab: $tab)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            TabBar(tab: $tab)
        }
        .background(SkyBackground())
    }
}

/// iPad: a sidebar with sections and places, the content beside it.
struct TabletView: View {
    @EnvironmentObject var store: Store
    @State private var section: Int? = 0
    @State private var tab = 0

    var body: some View {
        NavigationSplitView {
            List(selection: $section) {
                Section {
                    Label("الآن", systemImage: "sun.max").tag(0)
                    Label("الخريطة", systemImage: "map").tag(1)
                    Label("تتبّع المطر", systemImage: "cloud.rain").tag(2)
                    Label("وضع الشاشة", systemImage: "rectangle.on.rectangle").tag(4)
                }
                Section("مدني") {
                    ForEach(store.allPlaces) { p in
                        Button { store.select(p); section = 0 } label: {
                            HStack {
                                Text(p.name).lineLimit(1)
                                Spacer()
                                if let b = store.briefs[p.id] { Text(Fmt.t(b.temp)).foregroundStyle(Theme.text2) }
                            }
                        }
                        .foregroundStyle(p.id == store.selected.id ? Theme.accentText : Theme.text)
                    }
                    Button { section = 3 } label: { Label("إضافة مدينة", systemImage: "plus") }
                }
            }
            .navigationTitle("مُزن")
            .task { await store.refreshBriefs() }
        } detail: {
            switch section ?? 0 {
            case 1: MapScreen()
            case 2: RainView()
            case 3: CitiesView(tab: $tab)
            case 4: DeskView()
            default: NowView(tab: $tab, wide: true)
            }
        }
        .onChange(of: tab) { _, t in section = [0, 1, 2, 3][max(0, min(3, t))] }
    }
}
