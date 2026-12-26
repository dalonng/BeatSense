import AANModels
import AAODesignSystem
import Charts
import SwiftUI

public struct HealthTrendChart: View {
  public enum Metric: Equatable, Sendable {
    /// Daily values are seconds asleep, grouped by local wake date.
    case sleepDuration
    case reading(HealthCardMetric)

    var connectsPoints: Bool {
      switch self {
      case .sleepDuration: true
      case let .reading(card): !card.usesSleepMedian
      }
    }
  }

  public struct Baseline {
    let range: HealthBaselineRange
    let medianLabel: LocalizedStringResource
    let usualRangeLabel: LocalizedStringResource

    public init(
      range: HealthBaselineRange,
      medianLabel: LocalizedStringResource,
      usualRangeLabel: LocalizedStringResource
    ) {
      self.range = range
      self.medianLabel = medianLabel
      self.usualRangeLabel = usualRangeLabel
    }
  }

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.locale) private var locale
  @ScaledMetric(relativeTo: .caption) private var chartHeight = 144.0
  @State private var selectedDay: Date?

  private let metric: Metric
  private let title: LocalizedStringResource
  private let noReadingLabel: LocalizedStringResource
  private let readings: [DailyHealthValue]
  private let interval: DateInterval
  private let periodDays: Int?
  private let calendar: Calendar
  private let defaultSummary: DefaultSummary
  private let baseline: Baseline?
  let segments: [LineSegment]

  public init(
    metric: Metric,
    title: LocalizedStringResource,
    noReadingLabel: LocalizedStringResource,
    readings: [DailyHealthValue],
    interval: DateInterval,
    calendar: Calendar,
    defaultSummary: DefaultSummary,
    connectsGaps: Bool = false,
    baseline: Baseline?
  ) {
    self.metric = metric
    self.title = title
    self.noReadingLabel = noReadingLabel
    self.readings = readings
    self.interval = interval
    // Count through the final evening. A midnight DST jump can make the first day start at 01:00.
    let span = calendar.dateComponents([.day], from: interval.start, to: interval.end - 1).day
    let resetsSelection = defaultSummary == .periodAverage || metric == .reading(.measurement(.vo2Max))
    periodDays = resetsSelection ? span.map { $0 + 1 } : nil
    self.calendar = calendar
    self.defaultSummary = defaultSummary
    self.baseline = baseline
    segments = metric.connectsPoints ? Self.lineSegments(readings, calendar: calendar, connectsGaps: connectsGaps) : []
  }

  public var body: some View {
    switch summary(for: selection) {
    case let .periodAverage(value, days):
      header(value: value, caption: Text(.trendsChartPeriodAverage(days, readings.count)))
    case let .day(date, value):
      header(value: value, caption: Text(date, format: dateFormat))
    case nil:
      EmptyView()
    }

    ZStack {
      // Interpolating different axis domains can detach points from lines and draw outside the plot.
      chart
        .id(periodDays)
        .transition(.opacity.combined(with: .scale(scale: 0.975, anchor: .trailing)))
    }
    .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: periodDays)
    .onChange(of: interval) {
      // Even a day shared by both ranges must give way to the new period's summary.
      if periodDays != nil {
        selectedDay = nil
      }
    }

    if segments.contains(where: \.isGap) {
      HStack(spacing: AppSpacing.small) {
        Self.legendLine(Self.gapStroke)
          .foregroundStyle(.tint)
        Text(.trendsChartGap)
          .font(.caption)
          .foregroundStyle(AppColors.secondaryText)
      }
    }

    if let baseline, case let .reading(card) = metric {
      HealthTrendBaselineLegend(metric: card.valueMetric, baseline: baseline)
    }
  }

  private var selection: Date? {
    selectedDay.flatMap { interval.start <= $0 && $0 < interval.end ? $0 : nil }
  }

  private var chart: some View {
    Chart {
      if let baseline {
        RectangleMark(
          yStart: .value(Text(baseline.usualRangeLabel), baseline.range.lowerBound),
          yEnd: .value(Text(baseline.usualRangeLabel), baseline.range.upperBound)
        )
        .foregroundStyle(.tint.opacity(HealthTrendBaselineLegend.rangeOpacity))
        .accessibilityHidden(true)
        RuleMark(y: .value(Text(baseline.medianLabel), baseline.range.median))
          .foregroundStyle(AppColors.secondaryText)
          .lineStyle(HealthTrendBaselineLegend.medianStroke)
          .accessibilityHidden(true)
      }

      lines

      ForEach(readings) { reading in
        PointMark(
          x: .value(.trendsChartDate, reading.day, unit: .day, calendar: calendar),
          y: .value(Text(title), axisValue(reading.value))
        )
        .foregroundStyle(.tint)
        .symbolSize(18)
        .accessibilityLabel(Text(reading.day, format: dateFormat))
        .accessibilityValue(spokenValue(reading.value))
      }

      if let selection {
        RuleMark(x: .value(.trendsChartDate, selection, unit: .day, calendar: calendar))
          .foregroundStyle(AppColors.secondaryText)
          .accessibilityHidden(true)
      }
    }
    .chartXScale(domain: interval.start ... interval.end)
    .chartYScale(domain: .automatic(includesZero: false, dataType: Double.self) { domain in
      // A single night or a sparse set of very similar VO₂ estimates still needs legible ticks.
      guard metric == .sleepDuration || metric == .reading(.measurement(.vo2Max)),
            let low = domain.min(), let high = domain.max(), high - low < 1
      else {
        return
      }
      let center = (low + high) / 2
      domain.append(max(0, center - 0.5))
      domain.append(center + 0.5)
    })
    .chartXAxis {
      AxisMarks(values: axisDays) { mark in
        let anchor: UnitPoint = if mark.index == 0 {
          .topLeading
        } else if mark.index == mark.count - 1 {
          .topTrailing
        } else {
          .top
        }
        AxisGridLine()
        AxisValueLabel(format: dateFormat, anchor: anchor)
      }
    }
    .chartYAxis {
      AxisMarks(values: .automatic(desiredCount: 3)) { mark in
        AxisGridLine()
        if metric == .sleepDuration, let hours = mark.as(Double.self) {
          AxisValueLabel {
            Text(Duration.seconds(hours * 3600), format: .units(allowed: [.hours, .minutes], width: .narrow))
          }
        } else if metric == .reading(.measurement(.bloodOxygen)) {
          AxisValueLabel(
            format: FloatingPointFormatStyle<Double>.Percent(locale: locale)
              .precision(.fractionLength(0 ... 1))
          )
        } else if metric == .reading(.measurement(.vo2Max)) {
          AxisValueLabel(format: FloatingPointFormatStyle<Double>(locale: locale).precision(.fractionLength(1)))
        } else {
          AxisValueLabel()
        }
      }
    }
    .chartOverlay { proxy in
      GeometryReader { geometry in
        Rectangle()
          .fill(.clear)
          .contentShape(.rect)
          .onTapGesture { location in
            guard let frame = proxy.plotFrame else {
              return
            }
            let plot = geometry[frame]
            guard plot.contains(location), let date: Date = proxy.value(atX: location.x - plot.minX) else {
              return
            }
            let day = calendar.startOfDay(for: date)
            selectedDay = selectedDay == day ? nil : day
          }
          .accessibilityHidden(true)
      }
    }
    .environment(\.calendar, calendar)
    .environment(\.timeZone, calendar.timeZone)
    .frame(height: chartHeight)
    .accessibilityLabel(Text(title))
  }

  private func header(value: Double?, caption: Text) -> some View {
    VStack(alignment: .leading, spacing: AppSpacing.tiny) {
      if let value {
        switch metric {
        case .sleepDuration:
          Text.sleepDuration(value, width: .abbreviated)
            .font(.title.weight(.semibold).monospacedDigit())
            .accessibilityLabel(spokenValue(value))
        case let .reading(card):
          TodayMetricValue(metric: card.valueMetric, value: value, style: .prominent)
        }
      } else {
        Text(noReadingLabel)
          .font(.title2.weight(.semibold))
      }
      caption
        .font(.caption)
        .foregroundStyle(AppColors.secondaryText)
    }
    .accessibilityElement(children: .combine)
  }

  private func axisValue(_ value: Double) -> Double {
    metric == .sleepDuration ? value / 3600 : value
  }

  private func spokenValue(_ value: Double) -> Text {
    switch metric {
    case .sleepDuration: Text.sleepDuration(value, width: .wide)
    case let .reading(card): TodayMetricValue.label(
        metric: card.valueMetric,
        value: value,
        locale: locale,
        spoken: true
      )
    }
  }

  private var dateFormat: Date.FormatStyle {
    Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).month(.abbreviated).day()
  }

  private var axisDays: [Date] {
    [
      interval.start,
      calendar.startOfDay(for: interval.start + interval.duration / 2),
      calendar.startOfDay(for: interval.end - 1),
    ]
  }
}

extension HealthTrendChart {
  public enum DefaultSummary: Sendable {
    case periodAverage
    case latest
  }

  enum Summary: Equatable {
    case periodAverage(value: Double, days: Int)
    case day(Date, value: Double?)
  }

  func summary(for selection: Date?) -> Summary? {
    if let selection {
      return .day(selection, value: readings.first { $0.day == selection }?.value)
    }
    guard let latest = readings.last else {
      return nil
    }
    switch defaultSummary {
    case .periodAverage:
      guard let periodDays else {
        return nil
      }
      // Each visible day contributes once, regardless of its underlying sample count.
      let mean = readings.reduce(0) { $0 + $1.value } / Double(readings.count)
      return .periodAverage(value: mean, days: periodDays)
    case .latest:
      return .day(latest.day, value: latest.value)
    }
  }
}

extension HealthTrendChart {
  struct LineSegment: Identifiable {
    let readings: ArraySlice<DailyHealthValue>
    let isGap: Bool

    /// Each series starts at a distinct edge, even when two gaps share a single reading.
    var id: Int {
      readings.startIndex
    }
  }

  private static let gapStroke = StrokeStyle(lineWidth: 2, dash: [3, 3])

  @ChartContentBuilder
  private var lines: some ChartContent {
    ForEach(segments) { segment in
      ForEach(segment.readings) { reading in
        LineMark(
          x: .value(.trendsChartDate, reading.day, unit: .day, calendar: calendar),
          y: .value(Text(title), axisValue(reading.value)),
          series: .value(Text(title), segment.id)
        )
        .foregroundStyle(.tint)
        .lineStyle(segment.isGap ? Self.gapStroke : StrokeStyle(lineWidth: 2))
        .accessibilityHidden(true)
      }
    }
  }

  static func legendLine(_ stroke: StrokeStyle) -> some View {
    Path { path in
      path.move(to: CGPoint(x: 0, y: 4))
      path.addLine(to: CGPoint(x: 16, y: 4))
    }
    .stroke(style: stroke)
    .frame(width: 16, height: 8)
    .accessibilityHidden(true)
  }

  private static func lineSegments(
    _ readings: [DailyHealthValue], calendar: Calendar, connectsGaps: Bool
  ) -> [LineSegment] {
    var segments: [LineSegment] = []
    var start = readings.startIndex

    func appendRun(until end: Int) {
      if end - start >= 2 {
        segments.append(LineSegment(readings: readings[start ..< end], isGap: false))
      }
    }

    for index in readings.indices.dropFirst() {
      let previous = index - 1
      let nextDay = calendar.dateInterval(of: .day, for: readings[previous].day)?.end
      guard nextDay != readings[index].day else {
        continue
      }
      appendRun(until: index)
      if connectsGaps, let nextDay, nextDay < readings[index].day {
        segments.append(LineSegment(readings: readings[previous ... index], isGap: true))
      }
      start = index
    }
    appendRun(until: readings.endIndex)
    return segments
  }
}
