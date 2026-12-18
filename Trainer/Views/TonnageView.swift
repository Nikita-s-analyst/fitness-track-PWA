import SwiftUI
import Charts

/// Переход к графикам тоннажа (value-навигация — чтобы открывать экран и из скриншотов)
struct TonnageRoute: Hashable {
    let template: WorkoutTemplate
}

/// Карточка внизу экрана шаблона: тоннаж последней тренировки и переход к графикам
struct TonnageCard: View {
    let template: WorkoutTemplate

    var body: some View {
        let last = template.finishedWorkouts.last { WorkoutService.tonnage($0) > 0 }
        NavigationLink(value: TonnageRoute(template: template)) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Тоннаж по тренировкам").font(.headline)
                    Spacer()
                    Text("график").font(.caption).foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }
                if let last {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(Fmt.num(WorkoutService.tonnage(last) / 1000) + " т").font(.title.weight(.heavy)).monospacedDigit()
                        PeriodChip(period: last.period)
                    }
                    Text("последняя тренировка · \(Fmt.day(last.startedAt))").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Появится после первой тренировки с весами").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .card(padding: 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("tonnageCard")
    }
}

/// Графики тоннажа шаблона — отдельно по каждому периоду, как у упражнений
struct TonnageView: View {
    let template: WorkoutTemplate

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Text("Сумма «вес × повторы» по всем выполненным подходам тренировки. Упражнения без веса в тоннаж не входят.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ForEach(Period.allCases) { p in
                    TonnageChartCard(points: WorkoutService.tonnageSeries(template: template, period: p), period: p)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background { AppBackground() }
        .navigationTitle("Тоннаж")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct TonnageChartCard: View {
    let points: [ChartPoint]
    let period: Period
    @State private var selected: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Circle().fill(period.color).frame(width: 9, height: 9)
                Text(period.title).font(.headline)
                Spacer()
                Text("\(points.count) \(Fmt.plural(points.count, "тренировка", "тренировки", "тренировок"))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if points.isEmpty {
                Text("На этом периоде тренировок с весами ещё не было")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 60)
            } else {
                stats
                chart
            }
        }
        .card()
    }

    private var stats: some View {
        let last = points.last!.value, first = points.first!.value, best = points.map(\.value).max() ?? 0
        let d = last - first
        return HStack(spacing: 8) {
            tile(Fmt.num(last), "последний, т", nil)
            tile(Fmt.num(best), "лучший, т", nil)
            tile(points.count > 1 ? Fmt.signed(d) : "—", "с начала", d > 0 ? Color.good : (d < 0 ? Color.bad : nil))
        }
    }

    private func tile(_ v: String, _ label: String, _ color: Color?) -> some View {
        VStack(spacing: 3) {
            Text(v).font(.headline).monospacedDigit().foregroundStyle(color ?? .primary)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.2), in: RoundedRectangle(cornerRadius: 12))
    }

    private var chart: some View {
        let lo = points.map(\.value).min() ?? 0, hi = points.map(\.value).max() ?? 1
        let pad = max((hi - lo) * 0.15, 0.1)
        let sel = selected.flatMap { d in points.min { abs($0.date.timeIntervalSince(d)) < abs($1.date.timeIntervalSince(d)) } }
        let c = period.color
        return Chart(points) { p in
            AreaMark(x: .value("Дата", p.date), yStart: .value("min", lo - pad), yEnd: .value("Тоннаж", p.value))
                .foregroundStyle(LinearGradient(colors: [c.opacity(0.3), c.opacity(0)], startPoint: .top, endPoint: .bottom))
                .interpolationMethod(.catmullRom)
            LineMark(x: .value("Дата", p.date), y: .value("Тоннаж", p.value))
                .foregroundStyle(c)
                .interpolationMethod(.catmullRom)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
            PointMark(x: .value("Дата", p.date), y: .value("Тоннаж", p.value))
                .foregroundStyle(c)
                .symbolSize(sel?.date == p.date ? 110 : 30)
            if let sel, sel.date == p.date {
                RuleMark(x: .value("Дата", p.date))
                    .foregroundStyle(.white.opacity(0.25))
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        VStack(spacing: 2) {
                            Text("\(Fmt.num(p.value)) т").font(.caption.weight(.bold))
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
}
