import SwiftUI
import AVFoundation

// Muzn 1.3 cards and helpers on the "الآن" screen.

struct TideCard: View {
    let tide: TideInfo
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CardTitle(title: "المد والجزر", trailing: tide.rising.map { $0 ? "يرتفع الآن" : "ينخفض الآن" })
            HStack(spacing: 8) {
                ForEach(Array(tide.extremes.enumerated()), id: \.offset) { _, x in
                    VStack(spacing: 3) {
                        Image(systemName: x.high ? "arrow.up" : "arrow.down").font(.system(size: 12, weight: .bold)).foregroundStyle(x.high ? Theme.cyan : Theme.text2)
                        Text(x.high ? "مدّ" : "جزر").font(.system(size: 11)).foregroundStyle(Theme.text2)
                        Text(Fmt.weekday(x.time) + " " + Fmt.hour(x.time)).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.7)
                        Text(String(format: "%+.2f م", x.level)).font(.system(size: 12)).foregroundStyle(Theme.text2)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 8).background(Theme.card2, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            Text("ارتفاع سطح البحر عن المتوسط. تقدير نموذجي من Open-Meteo Marine، وليس جدولاً ملاحياً.").font(.system(size: 10)).foregroundStyle(Theme.text2)
        }
        .card()
    }
}

/// Lightning seen by the MTG satellite near the place.
struct LightningCard: View {
    let km: Double
    let ageMin: Int?
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "bolt.fill").font(.system(size: 22)).foregroundStyle(km <= 25 ? Theme.red : Theme.amber)
            VStack(alignment: .leading, spacing: 2) {
                Text("برق على بعد \(Int(km.rounded())) كم").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                Text(km <= 25 ? "ابتعد عن الأماكن المكشوفة والماء." : "رُصد خلال آخر نصف ساعة" + (ageMin.map { " · قبل \($0) دقيقة" } ?? "") + " · القمر الصناعي MTG")
                    .font(.system(size: 12)).foregroundStyle(Theme.text2)
            }
            Spacer(minLength: 0)
        }
        .card()
    }
}

struct InfoLineCard: View {
    let icon: String
    let title: String
    var text: String
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.system(size: 20)).foregroundStyle(Theme.accentText).frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12)).foregroundStyle(Theme.text2)
                Text(text).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.text).multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
        }
        .card()
    }
}

/// Entry points to road weather and appointments.
struct ToolsRow: View {
    let appointment: Appointment?
    let verdict: String?
    var road: () -> Void
    var appointments: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            tool("car.fill", "طقس الطريق", "قبل أن تسافر", road)
            tool("calendar", "موعدي", appointment.map { $0.title } ?? verdict ?? "الطقس لموعدك", appointments)
        }
    }

    private func tool(_ icon: String, _ title: String, _ sub: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 18)).foregroundStyle(.white).frame(width: 38, height: 38).background(Theme.accent, in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
                    Text(sub).font(.system(size: 11)).foregroundStyle(Theme.text2).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .card(padding: 12, radius: 20)
        }
        .buttonStyle(.plain)
    }
}

// MARK: Reading aloud

enum Speech {
    private static let synth = AVSpeechSynthesizer()

    /// Reads the text in Arabic; a second call while speaking stops it.
    static func toggle(_ text: String) {
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate); return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? session.setActive(true)
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: "ar-SA")
        u.rate = AVSpeechUtteranceDefaultSpeechRate * 0.92
        synth.speak(u)
    }
}

// MARK: Sharing a weather card as a picture

struct ShareCardView: View {
    let place: String
    let temp: String
    let condition: String
    let range: String
    let sentence: String
    let code: Int
    let isDay: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(place).font(.system(size: 20, weight: .semibold))
                Spacer()
                Text("مُزن").font(.system(size: 14, weight: .bold)).foregroundStyle(Color(white: 0.7))
            }
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(temp).font(.system(size: 72, weight: .light))
                    Text(condition).font(.system(size: 16)).foregroundStyle(Color(white: 0.78))
                    Text(range).font(.system(size: 14)).foregroundStyle(Color(white: 0.65))
                }
                Spacer()
                WxGlyph(code: code, day: isDay, size: 84, onDark: true)
            }
            Text(sentence).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.fixed(0x9DE4F7)).fixedSize(horizontal: false, vertical: true)
            Text(Fmt.clock(Date()) + " · " + Fmt.weekday(Date())).font(.system(size: 11)).foregroundStyle(Color(white: 0.5))
        }
        .foregroundStyle(.white)
        .padding(24)
        .frame(width: 360, alignment: .leading)
        .background(Theme.fixed(0x14161D))
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.locale, Locale(identifier: "ar"))
    }
}

struct ShareImage: Identifiable {
    let id = UUID()
    let image: UIImage
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
