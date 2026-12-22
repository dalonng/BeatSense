import AACUseCases
import AAGComponents
import AAODesignSystem
import SwiftUI

/// Sparse estimates use the saved daily series. Switching periods only filters that series.
struct TodayCardioFitnessTrend: View {
  @State private var content: HealthTrendCard.Content?
  @State private var readID = UUID()

  let model: TodayViewModel
  let day: DateInterval
  let period: TrendsPeriod
  let refreshID: UUID

  var body: some View {
    let calendar = Calendar.current
    if let history = TrendsPeriod.ninetyDays.interval(endingAt: day.end, calendar: calendar),
       let visible = period.interval(endingAt: day.end, calendar: calendar)
    {
      Group {
        if let content {
          HealthTrendCard(
            content: content, interval: visible, calendar: calendar, defaultSummary: .latest,
            retryRead: {
              self.content = nil
              readID = UUID()
            }
          )
        } else {
          ProgressView(.todayHealthLoading)
        }
      }
      .task(id: readID) {
        do {
          let trend = try await model.readCardioFitness(in: history, calendar: calendar, refreshID: refreshID)
          content = .measurement(.vo2Max, series: .readings(trend.readings), baseline: trend.baseline)
        } catch {
          guard !Task.isCancelled, model.refreshID(for: .vo2Max) == refreshID else {
            return
          }
          content = .measurement(.vo2Max, series: .failed, baseline: nil)
        }
      }
    } else {
      Text(.todayHealthReadFailedAutoRetry)
        .foregroundStyle(AppColors.secondaryText)
    }
  }
}
