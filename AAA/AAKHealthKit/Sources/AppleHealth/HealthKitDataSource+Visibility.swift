import HealthKit

extension HealthKitDataSource {
  static let readAccessPredicates: [HKSamplePredicate<HKSample>] = HealthKitTypes.historySamples.map {
    .sample(type: $0)
  }

  func hasReadAccess() async throws -> Bool {
    let store = try availableSession().store
    do {
      // Only limited grants have a start date. Full access and denial both omit the type.
      HealthKitRequest.record(.authorizedBoundary, target: .history)
      let limited = try await store.earliestAuthorizedSampleDate(for: HealthKitTypes.historySamples)
      try Task.checkCancellation()
      if !limited.isEmpty {
        return true
      }
      // A single visible sample of any age confirms access, even outside the sync window.
      return try await hasVisibleSamples(matching: Self.readAccessPredicates, store: store)
    } catch {
      throw Self.serviceError(for: error, fallback: .queryFailed)
    }
  }

  func hasVisibleSamples(
    matching predicates: [HKSamplePredicate<some HKSample>], store: HKHealthStore
  ) async throws -> Bool {
    let probe = HKSampleQueryDescriptor(predicates: predicates, sortDescriptors: [], limit: 1)
    let visible: Bool
    do {
      HealthKitRequest.record(.visibilityProbe, target: .init(predicates))
      visible = try await !probe.result(for: store).isEmpty
    } catch let error as HKError where error.code == .errorNoData {
      visible = false
    }
    try Task.checkCancellation()
    return visible
  }
}
