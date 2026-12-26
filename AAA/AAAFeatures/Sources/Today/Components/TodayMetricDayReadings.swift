import AACUseCases
import AAGComponents
import AANModels
import SwiftUI

struct TodayMetricDayReadings<Content: View>: View {
  enum Phase: Equatable {
    case loading
    case readings(IntradayHealthReadings)
    case failed
  }

  @State private var phase = Phase.loading
  @State private var readID = UUID()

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
        HealthRetryView(message: Text(.todayHealthMetricFailed)) {
          phase = .loading
          readID = UUID()
        }
      }
    }
    .task(id: [refreshID, readID]) {
      do {
        let next: Phase = try await .readings(model.readTimeline(for: metric, in: interval, refreshID: refreshID))
        if phase != next {
          phase = next
        }
      } catch {
        guard !Task.isCancelled, model.refreshID(for: metric) == refreshID else {
          return
        }
        phase = .failed
      }
    }
  }
}
