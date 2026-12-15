import HealthKit

extension HealthKitDataSource {
  func hasVisibleSamples(
    matching predicate: HKSamplePredicate<some HKSample>, store: HKHealthStore
  ) async throws -> Bool {
    let probe = HKSampleQueryDescriptor(predicates: [predicate], sortDescriptors: [], limit: 1)
    let visible: Bool
    do {
      visible = try await !probe.result(for: store).isEmpty
    } catch let error as HKError where error.code == .errorNoData {
      visible = false
    }
    try Task.checkCancellation()
    return visible
  }
}
