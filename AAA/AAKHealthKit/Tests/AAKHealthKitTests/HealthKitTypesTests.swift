import AAKHealthKit
import HealthKit
import Testing

struct HealthKitTypesTests {
  @Test func `read scopes include sleep and the five history measurements`() {
    let measurements: Set<HKSampleType> = [
      HKQuantityType(.heartRate), HKQuantityType(.restingHeartRate), HKQuantityType(.heartRateVariabilitySDNN),
      HKQuantityType(.oxygenSaturation), HKQuantityType(.respiratoryRate),
    ]
    let sleep: Set<HKSampleType> = [HKCategoryType(.sleepAnalysis)]
    #expect(AppleHealthReadScope.heartRate.readTypes == [HKQuantityType(.heartRate)])
    #expect(AppleHealthReadScope.measurements.readTypes == measurements)
    #expect(AppleHealthReadScope.sleep.readTypes == sleep)
    #expect(AppleHealthReadScope.all.readTypes == measurements.union(sleep))
  }

  @Test func `the catalog groups five heart rate types, seven measurements, and sleep`() {
    let heartRateTypes: Set<HKSampleType> = [
      HKQuantityType(.heartRate),
      HKQuantityType(.restingHeartRate),
      HKQuantityType(.walkingHeartRateAverage),
      HKQuantityType(.heartRateVariabilitySDNN),
      HKQuantityType(.heartRateRecoveryOneMinute),
    ]
    let measurements = heartRateTypes.union([HKQuantityType(.oxygenSaturation), HKQuantityType(.respiratoryRate)])

    #expect(HealthKitTypes.heartRateTypes == heartRateTypes)
    #expect(HealthKitTypes.measurements == measurements)
    #expect(HealthKitTypes.all == measurements.union([HKCategoryType(.sleepAnalysis)]))
  }
}
