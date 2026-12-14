import AANModels
import AAODesignSystem
import Charts
import SwiftUI

public struct TodaySleepChart: View {
  @Environment(\.calendar) private var calendar
  @Environment(\.locale) private var locale
  @Environment(\.timeZone) private var timeZone
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @ScaledMetric(relativeTo: .footnote) private var rowHeight = 84.0

  private let session: SleepSession
  private let rows: [SleepSample.State]

  public init(session: SleepSession) {
    self.session = session
    rows = [.awake, .asleep, .rem, .core, .deep].filter { session.summary.stageDurations[$0] != nil }
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: AppSpacing.medium) {
      header
      timeline
      if !rows.contains(where: { $0 == .rem || $0 == .core || $0 == .deep }) {
        Text(.todaySleepStageUnavailable)
          .font(.subheadline)
          .foregroundStyle(AppColors.secondaryText)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var header: some View {
    let summary = session.summary
    return VStack(alignment: .leading, spacing: AppSpacing.tiny) {
      Text(.todaySleepDuration)
        .font(.subheadline.weight(.medium))
        .foregroundStyle(AppColors.secondaryText)
      if summary.asleepDuration < 60 {
        Text(.todaySleepStageUnderMinute)
          .font(.title2)
      } else {
        Text(Duration.seconds(summary.asleepDuration), format: .units(allowed: [.hours, .minutes], width: .abbreviated))
          .font(.largeTitle.weight(.semibold).monospacedDigit())
      }
      Text(summary.endDate, format: .dateTime.year().month(.wide).day())
        .font(.headline)
      SleepTimeRange(summary: summary)
        .font(.subheadline.monospacedDigit())
        .foregroundStyle(AppColors.secondaryText)
    }
    .accessibilityElement(children: .combine)
  }

  private var timeline: some View {
    let summary = session.summary
    let stages = session.stages
    let duration = summary.endDate.timeIntervalSince(summary.startDate)
    let padding = duration * 0.06
    let time = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: timeZone).hour().minute()
    let start = summary.startDate.addingTimeInterval(-padding)
    let end = summary.endDate.addingTimeInterval(padding)
    return Chart {
      ForEach(stages.indices, id: \.self) { index in
        if index > 0, stages[index - 1].interval.end == stages[index].interval.start {
          transition(from: stages[index - 1], to: stages[index])
        }
      }
      ForEach(stages, id: \.interval.start) { stage in
        let position = center(of: stage.state)
        RectangleMark(
          xStart: .value(.todayDayChartTime, stage.interval.start),
          xEnd: .value(.todayDayChartTime, stage.interval.end),
          yStart: .value(Text(stage.state.title), position - 0.22),
          yEnd: .value(Text(stage.state.title), position + 0.22)
        )
        .cornerRadius(5)
        .foregroundStyle(stage.state.color)
        .accessibilityLabel(Text(stage.state.title))
        .accessibilityValue(Text(stage.interval.start ..< stage.interval.end, format: .interval.hour().minute()))
      }
    }
    .chartXScale(domain: start ... end)
    .chartYScale(domain: 0 ... Double(rows.count))
    .chartYAxis(.hidden)
    .chartXAxis {
      AxisMarks(values: ticks(for: duration)) {
        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
        AxisValueLabel(format: duration < 300 ? time.second() : time, centered: false, anchor: .top)
      }
    }
    .chartPlotStyle { plot in
      let height = dynamicTypeSize.isAccessibilitySize ? rowHeight * 1.7 : rowHeight
      plot.frame(height: height * Double(rows.count))
        .overlay {
          VStack(spacing: 0) {
            ForEach(rows, id: \.self) { state in
              VStack(spacing: AppSpacing.tiny) {
                Divider()
                if let seconds = session.summary.stageDurations[state] {
                  SleepStageRow(state: state, seconds: seconds)
                    .font(.footnote)
                    .foregroundStyle(AppColors.primaryText)
                }
                Spacer(minLength: 0)
              }
              .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
          }
          .foregroundStyle(AppColors.secondaryText)
          .allowsHitTesting(false)
        }
    }
    .accessibilityLabel(Text(.todaySleepPeriod))
  }

  private func ticks(for duration: TimeInterval) -> AxisMarkValues {
    let count = dynamicTypeSize.isAccessibilitySize || duration < 300 ? 2 : 4
    guard duration >= 2 * 3600 else {
      return .automatic(desiredCount: count)
    }
    var local = calendar
    local.timeZone = timeZone
    let hours = Int(ceil(duration / 3600 / Double(count)))
    return .stride(by: .hour, count: hours, calendar: local)
  }

  /// Chart coordinates grow upward. Reserve the top of each row for its name and total.
  private func center(of state: SleepSample.State) -> Double {
    Double(rows.count - (rows.firstIndex(of: state) ?? 0)) - 0.68
  }

  private func transition(from previous: SleepSample, to next: SleepSample) -> some ChartContent {
    let source = center(of: previous.state)
    let destination = center(of: next.state)
    return RuleMark(
      x: .value(.todayDayChartTime, next.interval.start),
      yStart: .value(.todaySleepPeriod, source),
      yEnd: .value(.todaySleepPeriod, destination)
    )
    .lineStyle(StrokeStyle(lineWidth: 3))
    .foregroundStyle(LinearGradient(
      colors: [previous.state.color, next.state.color],
      startPoint: source > destination ? .top : .bottom,
      endPoint: source > destination ? .bottom : .top
    ))
    .opacity(0.24)
    .accessibilityHidden(true)
  }
}
