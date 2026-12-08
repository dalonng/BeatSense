import AAKHealthKit
import AANModels
import Foundation

extension HealthKitDataSource {
  func sleepSamples(in interval: DateInterval) async throws -> [SleepSample] {
    guard !Task.isCancelled else {
      throw CancellationError()
    }
    do {
      let query = try SleepSampleQuery(in: interval)
      return try await query.result(for: availableSession().store)
    } catch let error as AppleHealthError {
      throw error
    } catch {
      throw Self.serviceError(for: error, fallback: .queryFailed)
    }
  }
}
