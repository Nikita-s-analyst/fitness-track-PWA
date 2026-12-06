import SwiftUI

struct SummaryView: View {
    @Environment(\.dismiss) private var dismiss
    let workout: Workout
    @State private var appeared = false

    var body: some View {
        let s = WorkoutService.summary(workout)
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Image(systemName: s.records.isEmpty ? "checkmark.seal.fill" : "trophy.fill")
                        .font(.system(size: 64))
                        .foregroundStyle(s.records.isEmpty ? Color.good : Color.yellow)
                        .symbolEffect(.bounce, value: appeared)
                        .padding(.top, 20)
                    VStack(spacing: 4) {
                        Text(workout.name).font(.title2.weight(.bold)).multilineTextAlignment(.center)
                        Text(Fmt.longDay(workout.startedAt)).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 10) {
                        stat(Fmt.duration(s.duration), "время")
                        stat("\(s.setCount)", Fmt.plural(s.setCount, "подход", "подхода", "подходов"))
                        stat(Fmt.kg(s.tonnage), "тоннаж")
                    }
                    if !s.records.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("ЛИЧНЫЕ РЕКОРДЫ").font(.caption.weight(.semibold)).foregroundStyle(Color.accentBlue)
                            ForEach(s.records, id: \.self) { r in
                                Label(r, systemImage: "star.fill").symbolRenderingMode(.multicolor)
                            }
                        }
                        .card()
                        .scaleEffect(appeared ? 1 : 0.85)
                        .opacity(appeared ? 1 : 0)
                    }
                    Button { dismiss() } label: { Text("Готово").frame(maxWidth: .infinity) }
                        .primaryButton()
                        .padding(.top, 8)
                }
                .padding(16)
            }
            .background { AppBackground() }
            .sensoryFeedback(.success, trigger: appeared)
            .onAppear { withAnimation(.spring(duration: 0.6, bounce: 0.4).delay(0.2)) { appeared = true } }
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.title3.weight(.bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                .contentTransition(.numericText())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .card(padding: 12)
    }
}
