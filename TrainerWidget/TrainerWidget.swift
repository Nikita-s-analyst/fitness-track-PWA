import SwiftUI
import WidgetKit
import ActivityKit

// Плашка тренировки: экран блокировки и Dynamic Island

private func periodColor(_ raw: String) -> Color {
    switch raw {
    case "light": return Color(red: 0.20, green: 0.80, blue: 0.55)
    case "medium": return Color(red: 0.40, green: 0.60, blue: 1.0)
    case "heavy": return Color(red: 1.0, green: 0.55, blue: 0.25)
    default: return .white
    }
}

private let secondary = Color.white.opacity(0.62)

/// Время тренировки — считает сама система, обновлять плашку каждую секунду не нужно
private struct Elapsed: View {
    let start: Date
    var body: some View {
        Text(timerInterval: start...Date.distantFuture, countsDown: false)
            .monospacedDigit()
            .multilineTextAlignment(.trailing)
    }
}

private struct ProgressLine: View {
    let state: TrainerActivityAttributes.ContentState
    var showLabel = true
    var body: some View {
        HStack(spacing: 10) {
            ProgressView(value: state.progress)
                .tint(periodColor(state.period))
            if showLabel {
                Text("\(state.done) из \(state.total) подходов").font(.caption2).foregroundStyle(secondary).monospacedDigit()
            } else {
                Text("\(state.done) / \(state.total)").font(.caption2).foregroundStyle(secondary).monospacedDigit()
            }
        }
    }
}

private struct ExerciseBlock: View {
    let state: TrainerActivityAttributes.ContentState
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let ex = state.exercise {
                Text(ex).font(.headline).lineLimit(1)
                Text(detail).font(.caption).foregroundStyle(secondary).lineLimit(1)
            } else {
                Text("Все подходы сделаны").font(.headline)
                Text("Можно завершать тренировку").font(.caption).foregroundStyle(secondary)
            }
        }
    }
    private var detail: String {
        var parts = ["Подход \(state.setNumber) из \(state.setCount)", "цель \(state.target)"]
        if let p = state.previous { parts.append("прошлый \(p)") }
        return parts.joined(separator: " · ")
    }
}

private struct AppBadge: View {
    var size: CGFloat = 28
    var body: some View {
        Image(systemName: "dumbbell.fill")
            .font(.system(size: size * 0.5, weight: .bold))
            .foregroundStyle(Color.black)
            .frame(width: size, height: size)
            .background(Color(white: 0.95), in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
    }
}

struct LockScreenView: View {
    let context: ActivityViewContext<TrainerActivityAttributes>
    var body: some View {
        let s = context.state
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                AppBadge()
                Text(context.attributes.workoutName).font(.subheadline.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 4)
                Text(s.periodTitle).font(.caption.weight(.bold)).foregroundStyle(periodColor(s.period))
            }
            HStack(alignment: .bottom, spacing: 12) {
                ExerciseBlock(state: s)
                Spacer(minLength: 4)
                Elapsed(start: context.attributes.startedAt)
                    .font(.system(size: 28, weight: .bold))
                    .frame(maxWidth: 110, alignment: .trailing)
            }
            ProgressLine(state: s)
        }
        .padding(16)
        .foregroundStyle(.white)
        .activityBackgroundTint(Color.black.opacity(0.55))
        .activitySystemActionForegroundColor(.white)
    }
}

struct TrainerLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TrainerActivityAttributes.self) { context in
            LockScreenView(context: context)
                .environment(\.locale, Locale(identifier: "ru_RU"))
        } dynamicIsland: { context in
            let s = context.state
            let c = periodColor(s.period)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 8) {
                        AppBadge(size: 32)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(context.attributes.workoutName).font(.caption).foregroundStyle(secondary).lineLimit(1)
                            Text(s.periodTitle).font(.caption.weight(.bold)).foregroundStyle(c)
                        }
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Elapsed(start: context.attributes.startedAt)
                        .font(.title2.weight(.bold))
                        .frame(maxWidth: 100, alignment: .trailing)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        ExerciseBlock(state: s)
                        ProgressLine(state: s, showLabel: false)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                HStack(spacing: 4) {
                    Image(systemName: "dumbbell.fill").foregroundStyle(c)
                    if s.exercise != nil {
                        Text("\(s.setNumber)/\(s.setCount)").font(.caption.weight(.bold)).foregroundStyle(c).monospacedDigit()
                    }
                }
            } compactTrailing: {
                Elapsed(start: context.attributes.startedAt)
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: 52)
            } minimal: {
                Image(systemName: "dumbbell.fill").foregroundStyle(c)
            }
            .keylineTint(c)
        }
    }
}

@main
struct TrainerWidgetBundle: WidgetBundle {
    var body: some Widget { TrainerLiveActivity() }
}
