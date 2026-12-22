import AANModels
import AAODesignSystem
import Charts
import SwiftUI

struct RespiratoryRateTimeline {
  struct Point: Identifiable {
    let reading: IntradayHealthPoint
    let segment: Int

    var id: Date {
      reading.date
    }
  }

  private static let minimumSpacing: TimeInterval = 10 * 60

  let points: [Point]
  let interval: DateInterval

  init(day: DateInterval, points: [IntradayHealthPoint], calendar: Calendar) {
    // Walk the time-ordered readings backwards to keep the latest measurement, even across hour boundaries.
    var visible: [Point] = []
    var newerHour: DateInterval?
    var segment = 0
    for point in points.reversed() where (day.start ..< day.end).contains(point.date) {
      if let newer = visible.last, newer.reading.date.timeIntervalSince(point.date) < Self.minimumSpacing {
        continue
      }
      let hour = calendar.dateInterval(of: .hour, for: point.date)
      // Do not draw through an entire unmeasured hour, including on days when a local hour repeats.
      if let newerHour, let hour, hour.end < newerHour.start {
        segment += 1
      }
      visible.append(Point(reading: point, segment: segment))
      newerHour = hour
    }
    self.points = visible.reversed()
    let lastHour = visible.first.flatMap { calendar.dateInterval(of: .hour, for: $0.reading.date) }
    interval = DateInterval(start: day.start, end: min(lastHour?.end ?? day.end, day.end))
  }

  func nearestReading(to date: Date) -> IntradayHealthPoint? {
    points.min {
      abs($0.reading.date.timeIntervalSince(date)) < abs($1.reading.date.timeIntervalSince(date))
    }?.reading
  }
}

struct TodayRespiratoryRateChart<Heading: View>: View {
  @Environment(\.calendar) private var calendar
  @Environment(\.healthReferences) private var healthReferences
  @Environment(\.locale) private var locale
  @Environment(\.timeZone) private var timeZone
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @ScaledMetric(relativeTo: .caption) private var chartHeight = 108.0
  @State private var selectedDate: Date?

  let timeline: RespiratoryRateTimeline
  let emptyLabel: LocalizedStringResource
  let heading: Heading

  var body: some View {
    let time = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: timeZone).hour()
    let interval = timeline.interval
    let clockRepeats = timeZone.secondsFromGMT(for: interval.start) > timeZone.secondsFromGMT(for: interval.end)
    let minutes = time.hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits)
    let readingTime = clockRepeats ? minutes.timeZone() : minutes
    let points = timeline.points
    let selection = points.first { $0.id == selectedDate }?.reading
    let reference = healthReferences[.respiratoryRate]

    if let selection {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: AppSpacing.small) {
          heading
          Spacer(minLength: 0)
          selectionLabel(for: selection, time: readingTime, reference: reference)
        }
        VStack(alignment: .leading, spacing: AppSpacing.small) {
          heading
          selectionLabel(for: selection, time: readingTime, reference: reference)
        }
      }
    } else {
      heading
    }

    Chart {
      ForEach(points) { point in
        let reading = point.reading
        let date = PlottableValue.value(.todayDayChartTime, reading.date)
        let value = PlottableValue.value(.todayDayChartBreathsPerMinute, reading.value)
        LineMark(x: date, y: value, series: .value(.todayRespiratoryRateTimeline, point.segment))
          .foregroundStyle(AppColors.secondaryText.opacity(0.4))
          .lineStyle(StrokeStyle(lineWidth: 2))
          .accessibilityHidden(true)
        PointMark(x: date, y: value)
          .foregroundStyle(AppColors.tint)
          .symbolSize(point.id == selectedDate ? 52 : 28)
          .accessibilityLabel(Text(reading.date, format: readingTime))
          .accessibilityValue(TodayMetricValue.label(
            metric: .respiratoryRate, value: reading.value, locale: locale, spoken: true
          ))
      }
      if let selection {
        RuleMark(x: .value(.todayDayChartTime, selection.date))
          .foregroundStyle(AppColors.tint)
          .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
          .annotation(
            position: .bottom,
            spacing: AppSpacing.tiny,
            overflowResolution: .init(x: .fit(to: .plot), y: .disabled)
          ) {
            Text(selection.date, format: readingTime)
              .font(.caption2.monospacedDigit())
              .foregroundStyle(AppColors.secondaryText)
          }
          .accessibilityHidden(true)
      }
    }
    .chartXScale(domain: interval.start ... interval.end)
    .chartYScale(domain: .automatic(includesZero: true, dataType: Double.self) { domain in
      if let reference {
        domain.append(Double(reference.bounds.upperBound))
      }
    })
    .chartXAxis {
      AxisMarks(values: axisTimes) { mark in
        if points.isEmpty {
          AxisTick()
        } else {
          AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
        }
        let anchor: UnitPoint = if mark.index == 0 {
          .topLeading
        } else if mark.as(Date.self) == interval.end {
          .topTrailing
        } else {
          .top
        }
        if let date = mark.as(Date.self) {
          AxisValueLabel(centered: false, anchor: anchor, offsetsMarks: false, horizontalSpacing: 0) {
            Text(date, format: time)
              .opacity(selection == nil ? 1 : 0)
          }
        }
      }
    }
    .chartYAxis {
      if !points.isEmpty {
        AxisMarks(values: .automatic(desiredCount: 5)) {
          AxisGridLine()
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
              selectedDate = nil
              return
            }
            let nearest = timeline.nearestReading(to: date)?.date
            selectedDate = nearest == selectedDate ? nil : nearest
          }
          .accessibilityHidden(true)
      }
    }
    .frame(height: chartHeight)
    .accessibilityLabel(Text(.todayRespiratoryRateTimeline))
    .accessibilityHidden(points.isEmpty)
    .overlay {
      if points.isEmpty {
        Text(emptyLabel)
          .foregroundStyle(AppColors.secondaryText)
          .multilineTextAlignment(.center)
      }
    }
  }

  private func selectionLabel(
    for reading: IntradayHealthPoint,
    time: Date.FormatStyle,
    reference: HealthReferenceRange?
  ) -> some View {
    VStack(spacing: 0) {
      TodayMetricValue.label(metric: .respiratoryRate, value: reading.value, locale: locale)
        .fontWeight(.semibold)
      if let comparison = TodayReferenceComparison(
        metric: .respiratoryRate,
        value: reading.value,
        reference: reference
      ) {
        Text(comparison.status.label)
      }
    }
    .font(.caption2.monospacedDigit())
    .multilineTextAlignment(.center)
    .fixedSize(horizontal: false, vertical: true)
    .foregroundStyle(.white)
    .padding(.horizontal, AppPadding.small)
    .background {
      RoundedRectangle(cornerRadius: 5)
        .fill(AppColors.tint.mix(with: .black, by: 0.15))
        .padding(.vertical, -AppPadding.micro)
    }
    .accessibilityElement(children: .combine)
    .accessibilityValue(Text(reading.date, format: time))
  }

  private var axisTimes: [Date] {
    let interval = timeline.interval
    let hours = interval.duration / 3600
    if dynamicTypeSize.isAccessibilitySize {
      // On a full day both ends read midnight. Retain a distinct middle tick for long intervals.
      if hours > 12 {
        let middle = interval.start.addingTimeInterval((hours / 2).rounded(.down) * 3600)
        return [interval.start, middle, interval.end]
      }
      return [interval.start, interval.end]
    }
    let step: TimeInterval = hours <= 4 ? 1 : hours <= 12 ? 3 : 6
    return Array(stride(from: interval.start, through: interval.end, by: step * 3600))
  }
}
