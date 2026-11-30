import ActivityKit
import SwiftUI
import WidgetKit

/// Affichage de la Live Activity « mode voiture » au style ASCII.
struct CarActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CarActivityAttributes.self) { context in
            CarActivityView(state: context.state)
                .padding(12)
                .activityBackgroundTint(.black)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    MiniArt(lines: state.art, accent: accent(state), size: 5)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(state.title).font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(accent(state)).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    TimeLine(state: state)
                }
            } compactLeading: {
                Text(state.isPlaying ? "►" : "▌▌").font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(accent(state))
            } compactTrailing: {
                Text(state.title).font(.system(size: 11, design: .monospaced)).lineLimit(1).frame(maxWidth: 70)
            } minimal: {
                Text("♪").foregroundStyle(accent(state))
            }
        }
        .supplementalActivityFamilies([.small, .medium])
    }
}

func accent(_ state: CarActivityAttributes.ContentState) -> Color {
    state.hue.map { Color(hue: $0 / 360, saturation: 0.7, brightness: 1) } ?? Color(red: 1, green: 0.23, blue: 0.18)
}

/// Mini-pochette ASCII (lignes de caractères, couleur d'accent).
struct MiniArt: View {
    let lines: [String]
    let accent: Color
    var size: Double

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(line).font(.system(size: size, weight: .bold, design: .monospaced)).fixedSize()
            }
        }
        .foregroundStyle(accent.opacity(0.9))
    }
}

/// Temps écoulé qui avance tout seul, ou « EN PAUSE ».
struct TimeLine: View {
    let state: CarActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 6) {
            Text(state.isPlaying ? "►" : "▌▌").foregroundStyle(accent(state))
            if state.isPlaying, state.end > Date() {
                ProgressView(timerInterval: state.start...state.end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                    .tint(accent(state))
                Text(timerInterval: state.start...state.end, countsDown: false).monospacedDigit().frame(width: 44)
            } else {
                Text("EN PAUSE").foregroundStyle(.white.opacity(0.6))
                Spacer(minLength: 0)
            }
        }
        .font(.system(size: 11, weight: .bold, design: .monospaced))
    }
}

/// Écran verrouillé et CarPlay.
struct CarActivityView: View {
    @Environment(\.activityFamily) private var family
    let state: CarActivityAttributes.ContentState

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            MiniArt(lines: state.art, accent: accent(state), size: family == .small ? 4.5 : 6)
            VStack(alignment: .leading, spacing: 3) {
                Text(state.title).font(.system(size: family == .small ? 12 : 15, weight: .heavy, design: .monospaced))
                    .foregroundStyle(accent(state)).lineLimit(1)
                Text("// " + state.artist).font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                TimeLine(state: state)
            }
        }
        .foregroundStyle(.white)
    }
}
