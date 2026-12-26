import AACUseCases
import AAGComponents
import AANModels
import AAODesignSystem
import AARFoundation
import SwiftUI

struct TodayMetricDetailScreen: View {
  @Environment(\.calendar) private var calendar
  @Environment(\.locale) private var locale
  @Environment(\.timeZone) private var timeZone
  @State private var period = TodayChartPeriod.day
  @State private var fitnessPeriod = TrendsPeriod.ninetyDays

  let metric: TodayHealthMetric
  let model: TodayViewModel

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: AppSpacing.regular) {
        if model.phase != .ready {
          TodayLoadStatusView(phase: model.phase)
        } else if let day = model.clock.day.interval {
          chart(for: day)
            .id(model.clock.revision)
        } else {
          readError
        }
        TodayMetricAbout(metric: .measurement(metric), title: metric.localizedTitle)
      }
      .healthPageContent()
    }
    .scrollIndicators(.never, axes: .vertical)
    .safeAreaInset(edge: .top, spacing: 0) {
      switch metric {
      case .vo2Max: TrendsPeriodPicker(period: $fitnessPeriod, periods: [.thirtyDays, .ninetyDays])
      case .respiratoryRate: EmptyView()
      default: periodPicker
      }
    }
    .background(AppColors.groupedBackground)
    .tint(metric.tintColor)
    .navigationTitle(Text(metric.localizedTitle))
    .navigationBarTitleDisplayMode(.inline)
  }

  private var periodPicker: some View {
    Picker(selection: $period) {
      ForEach(TodayChartPeriod.allCases, id: \.self) { option in
        Text(verbatim: option.rawValue)
          .accessibilityLabel(spokenLabel(for: option))
          .tag(option)
      }
    } label: {
      Text(.todayChartTimeRange)
    }
    .healthPeriodPickerStyle()
  }

  private func spokenLabel(for period: TodayChartPeriod) -> Text {
    if let hours = period.hours {
      Text(Duration.seconds(hours * 3600), format: .units(allowed: [.hours], width: .wide))
    } else {
      Text(Duration.seconds(86400), format: .units(allowed: [.days], width: .wide))
    }
  }

  @ViewBuilder private func chart(for day: DateInterval) -> some View {
    if metric == .vo2Max {
      if model.measurement(for: metric) == .failed {
        readError
      } else if let refreshID = model.refreshID(for: metric) {
        TodayCardioFitnessTrend(model: model, day: day, period: fitnessPeriod, refreshID: refreshID)
          .id(refreshID)
      } else {
        ProgressView(.todayHealthLoading)
      }
    } else if metric == .respiratoryRate {
      readings(in: day) { readings in
        TodayRespiratoryRateReadings(
          title: .todayHealthRespiratoryRateAverage,
          systemImage: metric.titleSystemImage,
          day: day,
          average: readings.respiratoryRateAverage,
          points: readings.points,
          emptyLabel: .todayHealthEmptyToday
        )
      }
    } else if period == .day {
      chartSection(in: day)
    } else if let latest = model.measurement(for: metric).timestamp, day.halfOpenRange.contains(latest) {
      chartSection(in: period.interval(in: day, anchoredAt: latest, calendar: calendar))
    } else {
      TimelineView(.everyMinute) { context in
        chartSection(in: period.interval(in: day, anchoredAt: context.date, calendar: calendar))
      }
    }
  }

  private func chartSection(in interval: DateInterval) -> some View {
    VStack(alignment: .leading, spacing: AppSpacing.small) {
      Text(interval.start, format: .dateTime.year().month(.wide).day())
        .font(.headline)
        .accessibilityAddTraits(.isHeader)
      if period != .day {
        Text(interval.halfOpenRange.formatted(
          Date.IntervalFormatStyle(
            date: .omitted,
            time: .shortened,
            locale: locale,
            calendar: calendar,
            timeZone: timeZone
          )
        ))
        .font(.subheadline)
        .foregroundStyle(AppColors.secondaryText)
      }
      readings(in: interval) { readings in
        if metric == .bloodOxygen, let latest = readings.latest {
          VStack(alignment: .leading, spacing: AppSpacing.tiny) {
            HStack(alignment: .firstTextBaseline, spacing: AppSpacing.small) {
              Text(.todayHealthLatestReading)
              Text(latest.date, format: .dateTime.hour().minute())
                .monospacedDigit()
            }
            .font(.subheadline)
            .foregroundStyle(AppColors.secondaryText)
            TodayReferenceReading(metric: metric, value: latest.value)
          }
          .fontDesign(.rounded)
          .accessibilityElement(children: .combine)
        }
        TodayMetricDayChart(
          metric: metric, interval: interval, showsFullDay: period == .day, points: readings.points,
          emptyLabel: .todayHealthPeriodEmpty
        )
      }
    }
    .healthCardContent()
  }

  private var readError: some View {
    Text(.todayHealthReadFailedAutoRetry)
      .foregroundStyle(AppColors.secondaryText)
  }

  @ViewBuilder private func readings(
    in interval: DateInterval,
    @ViewBuilder content: @escaping (IntradayHealthReadings) -> some View
  ) -> some View {
    if model.measurement(for: metric) == .failed {
      readError
    } else if let refreshID = model.refreshID(for: metric) {
      TodayMetricDayReadings(
        metric: metric, interval: interval, refreshID: refreshID, model: model, content: content
      )
      .id(interval)
    } else {
      ProgressView(.todayHealthLoading)
    }
  }
}
