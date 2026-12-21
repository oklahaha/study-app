import ActivityKit
import SwiftUI
import WidgetKit

@main
struct MockTimerWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: MockTimerAttributes.self) { context in
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("\(context.attributes.bankCode) mock", systemImage: "timer")
                        .font(.headline)
                        .fixedSize(horizontal: true, vertical: false)
                    countdown(context)
                        .font(.title2.weight(.semibold))
                }
                if !context.isStale {
                    progress(context)
                }
            }
            .padding()
            .activitySystemActionForegroundColor(.indigo)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("\(context.attributes.bankCode) mock", systemImage: "timer")
                        .font(.headline)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    countdown(context).font(.headline)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if !context.isStale { progress(context) }
                }
            } compactLeading: {
                Text(context.attributes.bankCode).font(.caption2.bold()).foregroundStyle(.cyan)
            } compactTrailing: {
                if context.isStale {
                    Image(systemName: "timer").accessibilityLabel("Time’s up")
                } else {
                    Text(timerInterval: interval(context), countsDown: true, showsHours: false)
                        .font(.caption.monospacedDigit())
                        .multilineTextAlignment(.trailing)
                        .frame(width: 48)
                }
            } minimal: {
                if context.isStale {
                    Image(systemName: "timer").accessibilityLabel("Time’s up")
                } else {
                    ProgressView(timerInterval: interval(context), countsDown: true) { } currentValueLabel: { }
                        .progressViewStyle(.circular)
                        .tint(.cyan)
                        .accessibilityLabel("\(context.attributes.bankCode) mock time remaining")
                }
            }
        }
    }

    private func interval(_ context: ActivityViewContext<MockTimerAttributes>) -> ClosedRange<Date> {
        let end = context.state.deadline
        return end.addingTimeInterval(-Double(context.attributes.timeLimitSeconds))...end
    }

    @ViewBuilder private func countdown(_ context: ActivityViewContext<MockTimerAttributes>) -> some View {
        if context.isStale {
            Text("Time’s up").frame(maxWidth: .infinity, alignment: .trailing)
        } else {
            Text(timerInterval: interval(context), countsDown: true)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
                .accessibilityLabel("Time remaining")
                .accessibilityValue(Text(timerInterval: interval(context), countsDown: true))
        }
    }

    private func progress(_ context: ActivityViewContext<MockTimerAttributes>) -> some View {
        ProgressView(timerInterval: interval(context), countsDown: true)
            .labelsHidden()
            .accessibilityHidden(true)
    }
}
