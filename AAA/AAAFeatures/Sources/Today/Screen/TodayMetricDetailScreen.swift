import AACUseCases
import AAGComponents
import AANModels
import AAODesignSystem
import SwiftUI

struct TodayMetricDetailScreen: View {
  @Environment(\.calendar) private var calendar
  @Environment(\.locale) private var locale
  @Environment(\.timeZone) private var timeZone
  @State private var period = TodayChartPeriod.day

  let metric: TodayHealthMetric
  let model: TodayViewModel
  let day: DateInterval?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: AppSpacing.regular) {
        if model.phase != .ready {
          TodayAppleHealthSection(model: model)
        } else if let day {
          chart(for: day)
        } else {
          TodayMetricReadError(model: model)
        }
        if metric == .heartRate {
          TodayHeartRateAbout()
        } else if metric == .respiratoryRate {
          TodayRespiratoryRateAbout(title: metric.localizedTitle)
        }
      }
      .frame(maxWidth: 560)
      .padding(AppPadding.regular)
      .frame(maxWidth: .infinity)
    }
    .scrollIndicators(.never, axes: .vertical)
    .safeAreaInset(edge: .top, spacing: 0) {
      if metric != .respiratoryRate {
        periodPicker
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
    .pickerStyle(.segmented)
    .labelsHidden()
    .frame(maxWidth: 560)
    .padding(.horizontal, AppPadding.regular)
    .padding(.vertical, AppPadding.small)
    .frame(maxWidth: .infinity)
    .background(AppColors.groupedBackground)
  }

  private func spokenLabel(for period: TodayChartPeriod) -> Text {
    if let hours = period.hours {
      Text(Duration.seconds(hours * 3600), format: .units(allowed: [.hours], width: .wide))
    } else {
      Text(Duration.seconds(86400), format: .units(allowed: [.days], width: .wide))
    }
  }

  @ViewBuilder private func chart(for day: DateInterval) -> some View {
    if metric == .respiratoryRate {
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
    } else if let latest = model.measurement(for: metric).timestamp, (day.start ..< day.end).contains(latest) {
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
        Text((interval.start ..< interval.end).formatted(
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
        TodayMetricDayChart(
          metric: metric, interval: interval, showsFullDay: period == .day, points: readings.points,
          emptyLabel: .todayHealthPeriodEmpty
        )
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(AppPadding.regular)
    .background(AppColors.groupedSurface, in: .rect(cornerRadius: 16))
  }

  @ViewBuilder private func readings(
    in interval: DateInterval,
    @ViewBuilder content: @escaping (IntradayHealthReadings) -> some View
  ) -> some View {
    if model.measurement(for: metric) == .failed {
      TodayMetricReadError(model: model)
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

private struct TodayMetricDayReadings<Content: View>: View {
  enum Phase: Equatable {
    case loading
    case readings(IntradayHealthReadings)
    case failed
  }

  @State private var phase = Phase.loading

  let metric: TodayHealthMetric
  let interval: DateInterval
  let refreshID: UUID
  let model: TodayViewModel
  let content: (IntradayHealthReadings) -> Content

  var body: some View {
    Group {
      switch phase {
      case .loading:
        ProgressView(.todayHealthLoading)
      case let .readings(readings):
        content(readings)
      case .failed:
        TodayMetricReadError(model: model)
      }
    }
    .task(id: refreshID) {
      do {
        let next: Phase = try await .readings(model.readTimeline(for: metric, in: interval, refreshID: refreshID))
        if phase != next {
          phase = next
        }
      } catch {
        guard !Task.isCancelled else {
          return
        }
        phase = .failed
      }
    }
  }
}

private struct TodayMetricReadError: View {
  let model: TodayViewModel

  var body: some View {
    VStack(alignment: .leading, spacing: AppSpacing.small) {
      Text(.todayHealthMetricFailed)
      Button(action: model.reload) {
        Text(.todayHealthRetry)
      }
      .buttonStyle(.bordered)
      .disabled(model.isLoading)
    }
  }
}
