import SwiftUI

extension Color {
    static let accentBlue = Color(red: 0.42, green: 0.60, blue: 1.0)
    static let good = Color(red: 0.20, green: 0.83, blue: 0.60)
    static let bad = Color(red: 1.0, green: 0.42, blue: 0.42)
    static let bgBase = Color(red: 0.03, green: 0.035, blue: 0.06)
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

/// Карточка: на iOS 26 — системное Liquid Glass, на старых — материал
struct CardStyle: ViewModifier {
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.padding(padding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassEffect(.regular, in: .rect(cornerRadius: 24))
        } else {
            legacy(content)
        }
        #else
        legacy(content)
        #endif
    }
    private func legacy(_ content: Content) -> some View {
        content.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.12)))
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
