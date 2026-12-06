import SwiftUI
import SwiftData
import Charts

/// Три графика упражнения — отдельно по каждому периоду, по всей истории (без привязки к шаблону)
struct ExerciseHistoryView: View {
    let exercise: Exercise
    @AppStorage("metric") private var metric: Metric = .e1rm

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if exercise.kind == .weight {
                    Picker("Метрика", selection: $metric.animation(.spring)) {
                        ForEach(Metric.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Text(metric == .e1rm
                         ? "Лучший подход каждой тренировки по формуле Эпли: вес × (1 + повторы/30). Это оценка, а не реальный максимум."
                         : "Самый тяжёлый подход каждой тренировки.")
                        .font(.footnote).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text("Упражнение со своим весом: график по максимуму повторов за подход.")
                        .font(.footnote).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(Period.allCases) { p in
                    PeriodChartCard(exercise: exercise, period: p, metric: metric)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background { AppBackground() }
        .navigationTitle(exercise.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct PeriodChartCard: View {
    let exercise: Exercise
    let period: Period
    let metric: Metric
    @State private var selected: Date?
    @State private var showAll = false

    var body: some View {
        let pts = WorkoutService.series(exercise: exercise, period: period, metric: metric)
        let unit = exercise.kind == .reps ? "повт." : "кг"
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Circle().fill(period.color).frame(width: 9, height: 9)
                Text(period.title).font(.headline)
                Spacer()
                Text("\(pts.count) \(Fmt.plural(pts.count, "тренировка", "тренировки", "тренировок"))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if pts.isEmpty {
                Text("На этом периоде упражнение ещё не делал")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 60)
            } else {
                stats(pts, unit: unit)
                chart(pts, unit: unit)
                history(pts)
            }
        }
        .card()
    }

    private func stats(_ pts: [ChartPoint], unit: String) -> some View {
        let last = pts.last!.value, first = pts.first!.value, best = pts.map(\.value).max() ?? 0
        let d = last - first
        return HStack(spacing: 8) {
            tile(Fmt.num(last), "последний, \(unit)", nil)
            tile(Fmt.num(best), "лучший, \(unit)", nil)
            tile(pts.count > 1 ? Fmt.signed(d) : "—", "с начала", d > 0 ? Color.good : (d < 0 ? Color.bad : nil))
        }
    }

    private func tile(_ v: String, _ label: String, _ color: Color?) -> some View {
        VStack(spacing: 3) {
            Text(v).font(.headline).monospacedDigit().foregroundStyle(color ?? .primary)
                .contentTransition(.numericText())
            Text(label).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.2), in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private func chart(_ pts: [ChartPoint], unit: String) -> some View {
        let lo = pts.map(\.value).min() ?? 0, hi = pts.map(\.value).max() ?? 1
        let pad = max((hi - lo) * 0.15, 1)
        let sel = selected.flatMap { d in pts.min { abs($0.date.timeIntervalSince(d)) < abs($1.date.timeIntervalSince(d)) } }
        let c = period.color
        Chart(pts) { p in
            AreaMark(x: .value("Дата", p.date), yStart: .value("min", lo - pad), yEnd: .value("Значение", p.value))
                .foregroundStyle(LinearGradient(colors: [c.opacity(0.3), c.opacity(0)], startPoint: .top, endPoint: .bottom))
                .interpolationMethod(.catmullRom)
            LineMark(x: .value("Дата", p.date), y: .value("Значение", p.value))
                .foregroundStyle(c)
                .interpolationMethod(.catmullRom)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
            PointMark(x: .value("Дата", p.date), y: .value("Значение", p.value))
                .foregroundStyle(c)
                .symbolSize(sel?.date == p.date ? 110 : 30)
            if let sel, sel.date == p.date {
                RuleMark(x: .value("Дата", p.date))
                    .foregroundStyle(.white.opacity(0.25))
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        VStack(spacing: 2) {
                            Text("\(Fmt.num(p.value)) \(unit)").font(.caption.weight(.bold))
                            Text(Fmt.day(p.date)).font(.caption2).foregroundStyle(.secondary)
                        }
                        .padding(6)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
                    }
            }
        }
        .chartYScale(domain: (lo - pad)...(hi + pad))
        .chartXSelection(value: $selected)
        .frame(height: 170)
        .sensoryFeedback(.selection, trigger: sel?.date)
    }

    @ViewBuilder
    private func history(_ pts: [ChartPoint]) -> some View {
        let list = Array(pts.reversed())
        let shown = showAll ? list : Array(list.prefix(3))
        VStack(alignment: .leading, spacing: 0) {
            ForEach(shown) { p in
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Fmt.longDay(p.date)).font(.caption.weight(.semibold))
                        Text(p.sets.map { Fmt.set($0, kind: exercise.kind) }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(Fmt.num(p.value)).font(.caption.weight(.bold)).monospacedDigit()
                }
                .padding(.vertical, 7)
            }
            if list.count > 3 {
                Button(showAll ? "Свернуть" : "Вся история (\(list.count))") {
                    withAnimation(.snappy) { showAll.toggle() }
                }
                .font(.caption.weight(.semibold))
                .padding(.top, 4)
            }
        }
    }
}
