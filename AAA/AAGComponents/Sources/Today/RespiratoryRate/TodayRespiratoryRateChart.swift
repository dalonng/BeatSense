import AANModels
import AAODesignSystem
import Charts
import SwiftUI

struct RespiratoryRateTimeline {
  struct Point {
    let reading: IntradayHealthPoint
    let segment: Int

    var referenceLabel: LocalizedStringResource {
      // Compare at the precision displayed by TodayMetricValue. This is a general adult reference,
      // since the sample carries neither an age nor a resting-state determination.
      switch (reading.value * 10).rounded(.toNearestOrEven) / 10 {
      case ..<12: .todayRespiratoryRateBelowRange
      case 12 ... 20: .todayRespiratoryRateWithinRange
      default: .todayRespiratoryRateAboveRange
      }
    }
  }

  let points: [Point]
  let interval: DateInterval

  init(day: DateInterval, points: [IntradayHealthPoint], calendar: Calendar) {
    // The verified timeline is time-ordered. Keep the full day query, but fit the chart to the last measured hour.
    var previousHour: DateInterval?
    var segment = 0
    self.points = points.compactMap { reading in
      guard (day.start ..< day.end).contains(reading.date) else {
        return nil
      }
      let hour = calendar.dateInterval(of: .hour, for: reading.date)
      // An hour with no readings breaks the line, including on days with a repeated local hour.
      if let previousHour, let hour, previousHour.end < hour.start {
        segment += 1
      }
      previousHour = hour
      return Point(reading: reading, segment: segment)
    }
    interval = DateInterval(start: day.start, end: min(previousHour?.end ?? day.end, day.end))
  }
}

struct TodayRespiratoryRateChart: View {
  @Environment(\.calendar) private var calendar
  @Environment(\.locale) private var locale
  @Environment(\.timeZone) private var timeZone
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @ScaledMetric(relativeTo: .caption) private var chartHeight = 108.0

  let timeline: RespiratoryRateTimeline
  let emptyLabel: LocalizedStringResource

  var body: some View {
    let time = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: timeZone).hour()
    let interval = timeline.interval
    let clockRepeats = timeZone.secondsFromGMT(for: interval.start) > timeZone.secondsFromGMT(for: interval.end)
    let readingTime = clockRepeats ? time.minute().timeZone() : time.minute()
    let points = timeline.points
    Chart(points.enumerated(), id: \.offset) { _, point in
      let reading = point.reading
      let date = PlottableValue.value(.todayDayChartTime, reading.date)
      let value = PlottableValue.value(.todayDayChartBreathsPerMinute, reading.value)
      LineMark(x: date, y: value, series: .value(.todayRespiratoryRateTimeline, point.segment))
        .foregroundStyle(AppColors.secondaryText.opacity(0.4))
        .lineStyle(StrokeStyle(lineWidth: 2))
        .accessibilityHidden(true)
      PointMark(x: date, y: value)
        .foregroundStyle(AppColors.tint)
        .symbolSize(48)
        .accessibilityLabel(Text(reading.date, format: readingTime))
        .accessibilityValue(TodayMetricValue.label(
          metric: .respiratoryRate, value: reading.value, locale: locale, spoken: true
        ))
    }
    .chartXScale(domain: interval.start ... interval.end)
    .chartYScale(domain: .automatic(includesZero: true, dataType: Double.self) { domain in
      domain.append(20)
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
