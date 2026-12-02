import SwiftUI

/// "موعدي": appointments with the weather's verdict, and a notice when the forecast for one changes.
struct AppointmentsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var list: [Appointment] = []
    @State private var verdicts: [String: (level: Int, text: String)] = [:]
    @State private var adding = false

    private func color(_ level: Int) -> Color { [Theme.green, Theme.fixed(0xE8B500), Theme.fixed(0xF08A1F), Theme.red][max(0, min(3, level))] }

    var body: some View {
        NavigationStack {
            List {
                if list.isEmpty {
                    Text("أضف موعداً مثل «غداً العصر ٤» ليخبرك التطبيق برأي الطقس فيه وينبّهك إن تغيّر التوقع.")
                        .font(.system(size: 14)).foregroundStyle(Theme.text2).listRowBackground(Color.clear)
                }
                ForEach(list) { a in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(a.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text)
                        Text(Fmt.weekday(a.date) + " " + Fmt.clock(a.date) + " · " + a.placeName).font(.system(size: 12)).foregroundStyle(Theme.text2)
                        if let v = verdicts[a.id] {
                            HStack(spacing: 6) {
                                Circle().fill(color(v.level)).frame(width: 10, height: 10)
                                Text(v.text).font(.system(size: 13, weight: .medium)).foregroundStyle(v.level >= 2 ? color(v.level) : Theme.text)
                            }
                        } else {
                            Text(a.date < Date() ? "انتهى" : "لم يصل التوقع إلى هذا الوقت بعد").font(.system(size: 12)).foregroundStyle(Theme.text2)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .onDelete { idx in
                    for i in idx { Appointments.remove(list[i].id) }
                    list = Appointments.load()
                }
            }
            .navigationTitle("موعدي")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("تم") { dismiss() } }
                ToolbarItem(placement: .cancellationAction) { Button { adding = true } label: { Image(systemName: "plus") } }
            }
            .sheet(isPresented: $adding, onDismiss: { list = Appointments.load() }) { AddAppointment().environmentObject(store) }
            .task {
                Appointments.prune()
                list = Appointments.load()
            }
            .task(id: list) { await loadVerdicts() }
        }
    }

    private func loadVerdicts() async {
        var out: [String: (level: Int, text: String)] = [:]
        for a in list where a.date > Date() {
            guard let f = try? await API.forecast(lat: a.lat, lon: a.lon, days: 7),
                  let v = MuznCore.appointmentVerdict(Notify.hours(f, Extras()), at: a.date.timeIntervalSince1970, th: store.settings.thresholds) else { continue }
            out[a.id] = v
        }
        verdicts = out
    }
}

private struct AddAppointment: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var placeID = ""
    @State private var date = Date().addingTimeInterval(5 * 3600)

    var body: some View {
        NavigationStack {
            Form {
                TextField("اسم الموعد", text: $title)
                Picker("المكان", selection: $placeID) {
                    ForEach(store.allPlaces) { p in Text(p.name).tag(p.id) }
                }
                DatePicker("الوقت", selection: $date, in: Date()..., displayedComponents: [.date, .hourAndMinute])
            }
            .navigationTitle("موعد جديد")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("حفظ") {
                        let p = store.allPlaces.first { $0.id == placeID } ?? store.selected
                        Appointments.add(Appointment(id: UUID().uuidString, title: title.isEmpty ? "موعد" : title, placeName: p.name,
                                                     lat: p.lat, lon: p.lon, date: date, lastLevel: nil))
                        Task { _ = await Notify.requestPermission() }
                        dismiss()
                    }
                }
                ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { dismiss() } }
            }
            .onAppear { if placeID.isEmpty { placeID = store.selected.id } }
        }
    }
}
