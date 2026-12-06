import SwiftUI

struct SummaryView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var ctx
    let workout: Workout
    var change: TemplateChange? = nil
    @State private var appeared = false
    @State private var askChange = false
    @State private var savedChange = false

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
            .onAppear {
                withAnimation(.spring(duration: 0.6, bounce: 0.4).delay(0.2)) { appeared = true }
                if change != nil && !savedChange {
                    Task { try? await Task.sleep(for: .seconds(0.7)); askChange = true }
                }
            }
            .alert("Программа изменилась", isPresented: $askChange) {
                Button("Сохранить в шаблон") {
                    if let c = change { WorkoutService.saveTemplate(c.draft, in: ctx); savedChange = true }
                }
                Button("Оставить как было", role: .cancel) {}
            } message: {
                if let c = change {
                    Text("Сохранить изменения в «\(c.templateName)»?\n\n" + c.lines.joined(separator: "\n"))
                }
            }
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
