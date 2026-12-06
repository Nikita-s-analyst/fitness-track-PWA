import SwiftUI

extension Color {
    static let accentBlue = Color(red: 0.42, green: 0.60, blue: 1.0)
    static let good = Color(red: 0.20, green: 0.83, blue: 0.60)
    static let bad = Color(red: 1.0, green: 0.42, blue: 0.42)
    static let bgBase = Color(red: 0.03, green: 0.035, blue: 0.06)
}

extension Period {
    var color: Color {
        switch self {
        case .light: return Color(red: 0.20, green: 0.80, blue: 0.55)
        case .medium: return Color(red: 0.40, green: 0.60, blue: 1.0)
        case .heavy: return Color(red: 1.0, green: 0.55, blue: 0.25)
        }
    }
}

/// Переключатель периода — стеклянная капсула со «скользящей» подсветкой
struct PeriodPicker: View {
    @Binding var period: Period
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Period.allCases) { p in
                Button {
                    withAnimation(.spring(duration: 0.4, bounce: 0.3)) { period = p }
                } label: {
                    Text(p.title)
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .foregroundStyle(period == p ? Color.primary : Color.secondary)
                        .background {
                            if period == p {
                                Capsule().fill(p.color.opacity(0.32))
                                    .overlay(Capsule().strokeBorder(p.color.opacity(0.5), lineWidth: 1))
                                    .matchedGeometryEffect(id: "selected", in: ns)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .glass(Capsule())
        .sensoryFeedback(.selection, trigger: period)
    }
}

/// Небольшая метка периода
struct PeriodChip: View {
    let period: Period?
    var body: some View {
        if let p = period {
            Text(p.title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 9).padding(.vertical, 3)
                .background(p.color.opacity(0.22), in: Capsule())
                .foregroundStyle(p.color)
        }
    }
}

/// Тёмный фон с цветными пятнами — чтобы стеклу было что преломлять
struct AppBackground: View {
    var body: some View {
        ZStack {
            Color.bgBase
            Circle().fill(Color(red: 0.25, green: 0.36, blue: 1)).frame(width: 380).blur(radius: 100)
                .offset(x: -140, y: -320).opacity(0.55)
            Circle().fill(Color(red: 0, green: 0.72, blue: 0.63)).frame(width: 300).blur(radius: 100)
                .offset(x: 170, y: 60).opacity(0.32)
            Circle().fill(Color(red: 0.54, green: 0.24, blue: 1)).frame(width: 320).blur(radius: 110)
                .offset(x: -120, y: 400).opacity(0.32)
        }
        .ignoresSafeArea()
    }
}

/// Обычная карточка — матовая, без стекла
struct CardStyle: ViewModifier {
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(0.07)))
    }
}

/// Стеклянная плашка: на iOS 26 — системное Liquid Glass, на старых — материал
struct GlassStyle<S: Shape>: ViewModifier {
    var shape: S
    var tint: Color? = nil
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.glassEffect(tint.map { Glass.regular.tint($0.opacity(0.35)) } ?? .regular, in: shape)
        } else {
            legacy(content)
        }
        #else
        legacy(content)
        #endif
    }
    private func legacy(_ content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: shape)
            .overlay(shape.stroke(Color.white.opacity(0.14)))
    }
}

/// Главная кнопка: стеклянная «prominent» на iOS 26
struct PrimaryButtonStyleModifier: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.buttonStyle(.glassProminent).controlSize(.large)
        } else {
            content.buttonStyle(.borderedProminent).controlSize(.large)
        }
        #else
        content.buttonStyle(.borderedProminent).controlSize(.large)
        #endif
    }
}

struct SecondaryButtonStyleModifier: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.buttonStyle(.glass).controlSize(.large)
        } else {
            content.buttonStyle(.bordered).controlSize(.large)
        }
        #else
        content.buttonStyle(.bordered).controlSize(.large)
        #endif
    }
}

extension View {
    func card(padding: CGFloat = 16) -> some View { modifier(CardStyle(padding: padding)) }
    func glass<S: Shape>(_ shape: S, tint: Color? = nil) -> some View { modifier(GlassStyle(shape: shape, tint: tint)) }
    func primaryButton() -> some View { modifier(PrimaryButtonStyleModifier()) }
    func secondaryButton() -> some View { modifier(SecondaryButtonStyleModifier()) }
}

enum Fmt {
    static let ru = Locale(identifier: "ru_RU")

    static func num(_ x: Double, digits: Int = 1) -> String {
        x.formatted(.number.precision(.fractionLength(0...digits)).grouping(.never).locale(ru))
    }
    static func signed(_ x: Double) -> String { (x > 0 ? "+" : "") + num(x) }
    static func kg(_ x: Double) -> String { x >= 1000 ? num(x / 1000) + " т" : num(x, digits: 0) + " кг" }

    static func duration(_ t: TimeInterval) -> String {
        let s = max(0, Int(t)), h = s / 3600, m = s % 3600 / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
    static func day(_ d: Date) -> String { d.formatted(.dateTime.day().month(.abbreviated).locale(ru)) }
    static func longDay(_ d: Date) -> String { d.formatted(.dateTime.weekday(.abbreviated).day().month(.wide).locale(ru)) }

    static func set(_ s: WorkoutSet, kind: ExerciseKind) -> String {
        kind == .reps ? "\(s.reps ?? 0)" : "\(num(s.weight ?? 0, digits: 2)) × \(s.reps ?? 0)"
    }

    static func plural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
        let m10 = n % 10, m100 = n % 100
        if m10 == 1 && m100 != 11 { return one }
        if (2...4).contains(m10) && !(12...14).contains(m100) { return few }
        return many
    }
}

/// Текущее время тренировки, обновляется каждую секунду
struct ElapsedText: View {
    let start: Date
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            Text(Fmt.duration(ctx.date.timeIntervalSince(start))).monospacedDigit()
        }
    }
}

/// Всплывающее сообщение сверху
struct ToastView: View {
    @Binding var text: String?
    var body: some View {
        ZStack {
            if let t = text {
                Text(t)
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18).padding(.vertical, 11)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.top, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task(id: t) {
                        try? await Task.sleep(for: .seconds(2.2))
                        withAnimation(.spring) { text = nil }
                    }
            }
        }
        .animation(.spring(duration: 0.4, bounce: 0.3), value: text)
    }
}
