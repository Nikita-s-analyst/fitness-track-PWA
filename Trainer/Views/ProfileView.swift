import SwiftUI
import SwiftData
import Charts

/// Что открыть на экране графика
enum ProfileChart: Hashable {
    case metric(BodyMetric)
    case derived(DerivedMetric)
}

struct ProfileView: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \BodyEntry.date) private var entries: [BodyEntry]
    @State private var path = NavigationPath()
    @State private var showMeasure = false
    @State private var editHeight = false
    @State private var heightText = ""
    @State private var toast: String?

    private var height: Double? { BodyCalc.latest(entries, .height) }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 14) {
                    summaryCard
                    Button { showMeasure = true } label: {
                        Label("Новый замер", systemImage: "plus").frame(maxWidth: .infinity)
                    }
                    .primaryButton()

                    VStack(alignment: .leading, spacing: 0) {
                        Text("ЗАМЕРЫ").font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.bottom, 4)
                        ForEach(BodyMetric.tracked) { m in
                            let pts = BodyCalc.points(entries, m)
                            NavigationLink(value: ProfileChart.metric(m)) {
                                MetricRow(title: m.title, unit: m.unit, points: pts, digits: 1)
                            }
                            .buttonStyle(.plain)
                            if m != BodyMetric.tracked.last { Divider().opacity(0.35) }
                        }
                    }
                    .card(padding: 14)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background { AppBackground() }
            .navigationTitle("Профиль")
            .navigationDestination(for: ProfileChart.self) { c in BodyChartView(chart: c) }
            .sheet(isPresented: $showMeasure) { MeasureSheet { toast = "Замер сохранён" } }
            .alert("Рост, см", isPresented: $editHeight) {
                TextField("188", text: $heightText).keyboardType(.decimalPad)
                Button("Сохранить") { saveHeight() }
                Button("Отмена", role: .cancel) {}
            }
            .overlay(alignment: .top) { ToastView(text: $toast) }
            .onAppear(perform: applyLaunchScreen)
        }
    }

    private var summaryCard: some View {
        let weight = BodyCalc.latest(entries, .weight)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Button {
                    heightText = height.map { Fmt.num($0) } ?? ""
                    editHeight = true
                } label: {
                    tile(height.map { Fmt.num($0) } ?? "—", "рост, см", icon: "pencil")
                }
                .buttonStyle(PressStyle())
                tile(weight.map { Fmt.num($0) } ?? "—", "вес, кг", icon: nil)
            }
            ForEach(DerivedMetric.allCases) { d in
                let pts = BodyCalc.derived(entries, d)
                NavigationLink(value: ProfileChart.derived(d)) {
                    DerivedRow(metric: d, value: pts.last?.value, missing: missingText(d))
                }
                .buttonStyle(.plain)
            }
        }
        .card(padding: 14)
    }

    private func tile(_ v: String, _ label: String, icon: String?) -> some View {
        VStack(spacing: 3) {
            HStack(spacing: 4) {
                Text(v).font(.title2.weight(.bold)).monospacedDigit()
                if let icon { Image(systemName: icon).font(.caption).foregroundStyle(.secondary) }
            }
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color.black.opacity(0.2), in: RoundedRectangle(cornerRadius: 14))
    }

    private func missingText(_ d: DerivedMetric) -> String {
        var need: [String] = []
        if height == nil { need.append("рост") }
        switch d {
        case .bmi: if BodyCalc.latest(entries, .weight) == nil { need.append("вес") }
        case .waistToHeight: if BodyCalc.latest(entries, .waist) == nil { need.append("талию") }
        case .bodyFat:
            if BodyCalc.latest(entries, .waist) == nil { need.append("талию") }
            if BodyCalc.latest(entries, .neck) == nil { need.append("шею") }
        }
        return need.isEmpty ? "—" : "нужно указать " + need.joined(separator: ", ")
    }

    private func saveHeight() {
        guard let v = SetRow.parse(heightText) else { toast = "Введи рост числом"; return }
        if let err = BodyCalc.save([.height: v], date: .now, in: ctx) { toast = err }
    }

    private func applyLaunchScreen() {
        guard path.isEmpty else { return }
        switch LaunchArgs.screen {
        case "metric": path.append(ProfileChart.metric(.weight))
        case "bodyfat": path.append(ProfileChart.derived(.bodyFat))
        case "measure": showMeasure = true
        default: break
        }
    }
}

/// Строка показателя: значение, изменение с первого замера, мини-график
struct MetricRow: View {
    let title: String
    let unit: String
    let points: [BodyPoint]
    let digits: Int

    var body: some View {
        let last = points.last?.value, first = points.first?.value
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                if let last {
                    HStack(spacing: 4) {
                        Text(Fmt.num(last, digits: digits)).font(.subheadline.weight(.bold)).monospacedDigit()
                        Text(unit).font(.caption).foregroundStyle(.secondary)
                        if let first, points.count > 1 {
                            Text(Fmt.signed(last - first)).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Text("нет замеров").font(.caption).foregroundStyle(.tertiary)
                }
            }
            Spacer(minLength: 8)
            if points.count > 1 { MiniChart(points: points).frame(width: 90, height: 34) }
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

struct DerivedRow: View {
    let metric: DerivedMetric
    let value: Double?
    let missing: String

    var body: some View {
        HStack {
            Text(metric.title).font(.subheadline.weight(.semibold))
            Spacer()
            if let v = value {
                let lvl = BodyCalc.level(metric, v)
                Text(lvl.text).font(.caption.weight(.semibold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(levelColor(lvl).opacity(0.2), in: Capsule())
                    .foregroundStyle(levelColor(lvl))
                Text(Fmt.num(v, digits: metric.digits) + metric.unit).font(.headline).monospacedDigit()
            } else {
                Text(missing).font(.caption).foregroundStyle(.tertiary)
            }
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

func levelColor(_ l: Level) -> Color {
    switch l.good {
    case .some(true): return .good
    case .some(false): return .orange
    case .none: return .accentBlue
    }
}

struct MiniChart: View {
    let points: [BodyPoint]
    var body: some View {
        let lo = points.map(\.value).min() ?? 0, hi = points.map(\.value).max() ?? 1
        let pad = max((hi - lo) * 0.15, 0.2)
        Chart(points) { p in
            LineMark(x: .value("Дата", p.date), y: .value("Значение", p.value))
                .foregroundStyle(Color.accentBlue)
                .interpolationMethod(.catmullRom)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: (lo - pad)...(hi + pad))
    }
}

/// Экран графика показателя
struct BodyChartView: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \BodyEntry.date) private var entries: [BodyEntry]
    let chart: ProfileChart
    @State private var selected: Date?

    private var title: String {
        switch chart { case .metric(let m): return m.title; case .derived(let d): return d.title }
    }
    private var unit: String {
        switch chart { case .metric(let m): return m.unit; case .derived(let d): return d.unit }
    }
    /// Единица с пробелом для кг/см и без пробела для %
    private var unitSuffix: String { unit.isEmpty || unit == "%" ? unit : " " + unit }
    private var digits: Int {
        switch chart { case .metric: return 1; case .derived(let d): return d.digits }
    }

    var body: some View {
        let pts: [BodyPoint] = {
            switch chart {
            case .metric(let m): return BodyCalc.points(entries, m)
            case .derived(let d): return BodyCalc.derived(entries, d)
            }
        }()
        let isWeight = chart == .metric(.weight)
        let avg = isWeight ? BodyCalc.rollingAverage(pts) : []
        ScrollView {
            VStack(spacing: 14) {
                if case .derived(let d) = chart {
                    Text(d.note).font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                }
                if pts.isEmpty {
                    ContentUnavailableView("Нет данных", systemImage: "ruler", description: Text("Добавь замер в профиле"))
                        .padding(.top, 30)
                } else {
                    VStack(spacing: 12) {
                        stats(pts)
                        chartView(pts, avg: avg)
                        if isWeight {
                            HStack(spacing: 14) {
                                legend(Color.accentBlue.opacity(0.5), "замеры")
                                legend(Color.accentBlue, "среднее за 7 дней")
                            }
                            .font(.caption).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .card()
                    history(pts)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background { AppBackground() }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func legend(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 5) { Circle().fill(c).frame(width: 8, height: 8); Text(t).foregroundStyle(.secondary) }
    }

    private func stats(_ pts: [BodyPoint]) -> some View {
        let last = pts.last!.value, first = pts.first!.value
        return HStack(spacing: 8) {
            tile(Fmt.num(last, digits: digits) + unitSuffix, "сейчас")
            tile(Fmt.num(first, digits: digits) + unitSuffix, "в начале")
            tile(pts.count > 1 ? (last - first > 0 ? "+" : "") + Fmt.num(last - first, digits: digits) : "—", "изменение")
        }
    }

    private func tile(_ v: String, _ label: String) -> some View {
        VStack(spacing: 3) {
            Text(v).font(.headline).monospacedDigit()
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.2), in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private func chartView(_ pts: [BodyPoint], avg: [BodyPoint]) -> some View {
        let all = pts.map(\.value) + avg.map(\.value)
        let lo = all.min() ?? 0, hi = all.max() ?? 1
        let pad = max((hi - lo) * 0.15, digits > 1 ? 0.01 : 0.3)
        let sel = selected.flatMap { d in pts.min { abs($0.date.timeIntervalSince(d)) < abs($1.date.timeIntervalSince(d)) } }
        let hasAvg = !avg.isEmpty
        Chart {
            ForEach(pts) { p in
                LineMark(x: .value("Дата", p.date), y: .value("Значение", p.value), series: .value("Ряд", "raw"))
                    .foregroundStyle(Color.accentBlue.opacity(hasAvg ? 0.45 : 1))
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: hasAvg ? 1.5 : 2.5, lineCap: .round))
                PointMark(x: .value("Дата", p.date), y: .value("Значение", p.value))
                    .foregroundStyle(Color.accentBlue.opacity(hasAvg ? 0.5 : 1))
                    .symbolSize(sel?.id == p.id ? 100 : (hasAvg ? 12 : 30))
            }
            ForEach(avg) { p in
                LineMark(x: .value("Дата", p.date), y: .value("Значение", p.value), series: .value("Ряд", "avg"))
                    .foregroundStyle(Color.accentBlue)
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
            }
            if let sel {
                RuleMark(x: .value("Дата", sel.date))
                    .foregroundStyle(.white.opacity(0.25))
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        VStack(spacing: 2) {
                            Text(Fmt.num(sel.value, digits: digits) + " " + unit).font(.caption.weight(.bold))
                            Text(Fmt.day(sel.date)).font(.caption2).foregroundStyle(.secondary)
                        }
                        .padding(6)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
                    }
            }
        }
        .chartYScale(domain: (lo - pad)...(hi + pad))
        .chartXSelection(value: $selected)
        .frame(height: 220)
        .sensoryFeedback(.selection, trigger: sel?.date)
    }

    @ViewBuilder
    private func history(_ pts: [BodyPoint]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("ИСТОРИЯ").font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.bottom, 6)
            ForEach(Array(pts.reversed().prefix(30))) { p in
                HStack {
                    Text(Fmt.longDay(p.date)).font(.subheadline)
                    Spacer()
                    Text(Fmt.num(p.value, digits: digits) + " " + unit).font(.subheadline.weight(.semibold)).monospacedDigit()
                    if case .metric(let m) = chart {
                        Menu {
                            Button("Удалить замер", systemImage: "trash", role: .destructive) { delete(m, at: p.date) }
                        } label: {
                            Image(systemName: "ellipsis").foregroundStyle(.secondary).frame(width: 28, height: 28)
                        }
                    }
                }
                .padding(.vertical, 8)
            }
        }
        .card(padding: 14)
    }

    private func delete(_ m: BodyMetric, at date: Date) {
        for e in entries where e.metricRaw == m.rawValue && e.date == date { ctx.delete(e) }
        WorkoutService.save(ctx)
    }
}

/// Новый замер: заполняешь только то, что мерил
struct MeasureSheet: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \BodyEntry.date) private var entries: [BodyEntry]
    var onSaved: () -> Void
    @State private var date = Date.now
    @State private var texts: [BodyMetric: String] = [:]
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Дата", selection: $date, in: ...Date.now, displayedComponents: .date)
                        .environment(\.locale, Fmt.ru)
                } footer: {
                    Text("Заполни только то, что мерил. Серым — прошлое значение.")
                }
                Section("Вес") { field(.weight) }
                Section("Обхваты, см") {
                    ForEach(BodyMetric.tracked.filter { $0 != .weight }) { field($0) }
                }
            }
            .scrollContentBackground(.hidden)
            .background { AppBackground() }
            .navigationTitle("Новый замер")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Сохранить", action: save).fontWeight(.semibold) }
            }
            .overlay(alignment: .top) { ToastView(text: $error) }
        }
    }

    private func field(_ m: BodyMetric) -> some View {
        HStack {
            Text(m.title)
            Spacer()
            TextField(BodyCalc.latest(entries, m).map { Fmt.num($0) } ?? m.unit, text: Binding(
                get: { texts[m] ?? "" }, set: { texts[m] = $0 }))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: 90)
            Text(m.unit).foregroundStyle(.secondary).frame(width: 26, alignment: .leading)
        }
    }

    private func save() {
        var values: [BodyMetric: Double] = [:]
        for (m, t) in texts where !t.trimmed.isEmpty {
            guard let v = SetRow.parse(t) else { error = "\(m.title): не число"; return }
            values[m] = v
        }
        // время — текущее, дата — выбранная
        let cal = Calendar.current
        var comps = cal.dateComponents([.year, .month, .day], from: date)
        let now = cal.dateComponents([.hour, .minute, .second], from: .now)
        comps.hour = now.hour; comps.minute = now.minute; comps.second = now.second
        if let err = BodyCalc.save(values, date: cal.date(from: comps) ?? date, in: ctx) { error = err; return }
        onSaved()
        dismiss()
    }
}
