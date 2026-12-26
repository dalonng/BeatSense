@testable import AAKHealthKit
import HealthKit
import Testing

struct HealthKitRequestTargetTests {
  private typealias Target = HealthKitRequest.Target

  @Test func `access checks and sync visibility probes keep distinct reasons`() {
    let access = HealthKitRequest(operation: .visibilityProbe, target: .history)
    #expect(access.reason == .accessCheck)
    HealthKitRequest.$reasonForRead.withValue(.initialSync) {
      #expect(HealthKitRequest(operation: .visibilityProbe, target: .heartRate).reason == .initialSync)
      #expect(HealthKitRequest(operation: .authorizedBoundary, target: .sleep).reason == .initialSync)
      HealthKitRequest.$reasonForRead.withValue(.backfill) {
        #expect(HealthKitRequest(operation: .anchoredPage, target: .sleep).reason == .backfill)
      }
      #expect(HealthKitRequest(operation: .anchoredPage, target: .sleep).reason == .initialSync)
    }
  }

  @Test func `registration and authorization count as separate actions within a feature`() {
    HealthKitRequest.$reasonForRead.withValue(.longevity) {
      #expect(HealthKitRequest(operation: .authorizationRequest, target: .physicalEffort).reason == .authorization)
      #expect(HealthKitRequest(operation: .observer, target: .physicalEffort).reason == .observation)
      #expect(HealthKitRequest(operation: .samples, target: .physicalEffort).reason == .longevity)
    }
  }

  @Test func `a combined visibility probe stays distinct from per-type probes and anchored pages`() {
    let probes = HealthKitDataSource.readAccessPredicates
    #expect(Target(probes) == .history)
    let expected: [HKSampleType: Target] = [
      HKQuantityType(.heartRate): .heartRate,
      HKQuantityType(.restingHeartRate): .restingHeartRate,
      HKQuantityType(.heartRateVariabilitySDNN): .heartRateVariability,
      HKQuantityType(.oxygenSaturation): .bloodOxygen,
      HKQuantityType(.respiratoryRate): .respiratoryRate,
      HKQuantityType(.vo2Max): .vo2Max,
      HKCategoryType(.sleepAnalysis): .sleep,
    ]
    #expect(Set(probes.map(\.sampleType)) == Set(expected.keys))
    for probe in probes {
      #expect(Target([probe]) == expected[probe.sampleType])
    }
    let effort = HealthKitDataSource.anchoredQuery(
      for: HealthKitTypes.physicalEffort, start: .distantPast, anchor: nil, limit: 512
    )
    #expect(Target(effort.predicates) == .physicalEffort)
  }

  @Test func `authorization targets describe the requested scope without expanding individual types`() {
    let requests: [(AppleHealthReadScope, Target)] = [
      (.heartRate, .heartRate), (.measurements, .measurements), (.sleep, .sleep), (.samples, .history),
      (.dateOfBirth, .dateOfBirth), (.longevityProfile, .longevityProfile), (.physicalEffort, .physicalEffort),
      (.all, .all),
    ]
    for (scope, expected) in requests {
      #expect(Target(scope) == expected)
    }
  }
}
