import SwiftUI
import SwiftData
import Charts

struct StatsView: View {
    @Query(sort: \WorkoutTemplate.position) private var templates: [WorkoutTemplate]
    @AppStorage("metric") private var metric: Metric = .e1rm

    var body: some View {
        let withHistory = templates.filter { !$0.finishedWorkouts.isEmpty }
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    Picker("Метрика", selection: $metric.animation(.spring)) {
                        ForEach(Metric.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Text(metric == .e1rm
                         ? "Лучший подход каждой тренировки по формуле Эпли: вес × (1 + повторы/30). Учитывает и вес, и повторы — это оценка, а не реальный максимум."
                         : "Самый тяжёлый подход каждой тренировки.")
                        .font(.footnote).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if withHistory.isEmpty {
                        ContentUnavailableView("Пока нет данных", systemImage: "chart.xyaxis.line",
                                               description: Text("Графики появятся после первой завершённой тренировки по шаблону"))
                            .padding(.top, 40)
                    }
                    ForEach(withHistory) { t in TemplateStatsCard(template: t, metric: metric) }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background { AppBackground() }
            .navigationTitle("Прогресс")
        }
    }
}

struct TemplateStatsCard: View {
    let template: WorkoutTemplate
    let metric: Metric

    var body: some View {
        let n = template.finishedWorkouts.count
        VStack(alignment: .leading, spacing: 4) {
            Text(template.name).font(.title3.weight(.bold))
            Text("\(n) \(Fmt.plural(n, "тренировка", "тренировки", "тренировок"))").font(.footnote).foregroundStyle(.secondary)
            ForEach(template.sortedItems) { x in
                if let ex = x.exercise {
                    let pts = WorkoutService.series(template: template, exercise: ex, metric: metric)
                    if !pts.isEmpty {
                        Divider().opacity(0.4).padding(.vertical, 6)
                        NavigationLink {
                            ExerciseChartView(template: template, exercise: ex)
                        } label: {
                            ExerciseRow(exercise: ex, points: pts)
                        }
                        .buttonStyle(PressStyle())
                    }
                }
            }
        }
        .card()
    }
}

struct ExerciseRow: View {
    let exercise: Exercise
    let points: [ChartPoint]

    var body: some View {
        let last = points.last?.value ?? 0, first = points.first?.value ?? 0, delta = last - first
        let unit = exercise.kind == .reps ? "повт." : "кг"
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(exercise.name).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 4) {
                    Text(Fmt.num(last)).font(.subheadline.weight(.bold)).foregroundStyle(.primary)
                        .contentTransition(.numericText())
                    Text(unit).font(.caption).foregroundStyle(.secondary)
                    if points.count > 1 {
                        Text(Fmt.signed(delta)).font(.caption.weight(.semibold))
                            .foregroundStyle(delta > 0 ? Color.good : (delta < 0 ? Color.bad : .secondary))
                    }
                }
            }
            Spacer(minLength: 8)
            Sparkline(points: points, up: delta >= 0).frame(width: 96, height: 38)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }
}

struct Sparkline: View {
    let points: [ChartPoint]
    let up: Bool
    var body: some View {
        let lo = points.map(\.value).min() ?? 0, hi = points.map(\.value).max() ?? 1
        let pad = max((hi - lo) * 0.15, 0.5)
        let color = up ? Color.good : Color.bad
        Chart(points) { p in
            AreaMark(x: .value("Дата", p.date), yStart: .value("min", lo - pad), yEnd: .value("Значение", p.value))
                .foregroundStyle(LinearGradient(colors: [color.opacity(0.3), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                .interpolationMethod(.catmullRom)
            LineMark(x: .value("Дата", p.date), y: .value("Значение", p.value))
                .foregroundStyle(color)
                .interpolationMethod(.catmullRom)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: (lo - pad)...(hi + pad))
        .chartLegend(.hidden)
    }
}

struct ExerciseChartView: View {
    let template: WorkoutTemplate
    let exercise: Exercise
    @AppStorage("metric") private var metric: Metric = .e1rm
    @State private var selected: Date?

    var body: some View {
        let pts = WorkoutService.series(template: template, exercise: exercise, metric: metric)
        let unit = exercise.kind == .reps ? "повт." : "кг"
        let last = pts.last?.value ?? 0, best = pts.map(\.value).max() ?? 0, first = pts.first?.value ?? 0
        let lo = pts.map(\.value).min() ?? 0, hi = best
        let pad = max((hi - lo) * 0.15, 1)
        let sel = selected.flatMap { d in pts.min { abs($0.date.timeIntervalSince(d)) < abs($1.date.timeIntervalSince(d)) } }
        ScrollView {
            VStack(spacing: 14) {
                Text(template.name).font(.footnote).foregroundStyle(.secondary)
                if exercise.kind == .weight {
                    Picker("Метрика", selection: $metric.animation(.spring)) {
                        ForEach(Metric.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                VStack(spacing: 14) {
                    HStack(spacing: 8) {
                        stat(Fmt.num(last), "последний, \(unit)", nil)
                        stat(Fmt.num(best), "лучший, \(unit)", nil)
                        stat(pts.count > 1 ? Fmt.signed(last - first) : "—", "с начала",
                             last - first > 0 ? Color.good : (last - first < 0 ? Color.bad : nil))
                    }
                    Chart(pts) { p in
                        AreaMark(x: .value("Дата", p.date), yStart: .value("min", lo - pad), yEnd: .value("Значение", p.value))
                            .foregroundStyle(LinearGradient(colors: [Color.accentBlue.opacity(0.35), Color.accentBlue.opacity(0)], startPoint: .top, endPoint: .bottom))
                            .interpolationMethod(.catmullRom)
                        LineMark(x: .value("Дата", p.date), y: .value("Значение", p.value))
                            .foregroundStyle(Color.accentBlue)
                            .interpolationMethod(.catmullRom)
                            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        PointMark(x: .value("Дата", p.date), y: .value("Значение", p.value))
                            .foregroundStyle(Color.accentBlue)
                            .symbolSize(sel?.date == p.date ? 120 : 36)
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
                    .frame(height: 230)
                    .sensoryFeedback(.selection, trigger: sel?.date)
                }
                .card()
                VStack(alignment: .leading, spacing: 0) {
                    Text("ИСТОРИЯ").font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.bottom, 8)
                    ForEach(pts.reversed()) { p in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Fmt.longDay(p.date)).font(.subheadline.weight(.semibold))
                                Text(p.sets.map { Fmt.set($0, kind: exercise.kind) }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(Fmt.num(p.value)).font(.subheadline.weight(.bold)).monospacedDigit()
                        }
                        .padding(.vertical, 10)
                        Divider().opacity(0.4)
                    }
                }
                .card()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background { AppBackground() }
        .navigationTitle(exercise.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func stat(_ v: String, _ label: String, _ color: Color?) -> some View {
        VStack(spacing: 3) {
            Text(v).font(.title3.weight(.bold)).monospacedDigit().foregroundStyle(color ?? .primary)
                .contentTransition(.numericText())
            Text(label).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(.black.opacity(0.2), in: RoundedRectangle(cornerRadius: 14))
    }
}
