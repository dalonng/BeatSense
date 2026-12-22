import AAKHealthKit
import HealthKit
import Testing

struct HealthKitTypesTests {
  @Test func `longevity requests remain separate from onboarding and sample visibility`() {
    let measurements: Set<HKObjectType> = [
      HKQuantityType(.heartRate), HKQuantityType(.restingHeartRate), HKQuantityType(.heartRateVariabilitySDNN),
      HKQuantityType(.oxygenSaturation), HKQuantityType(.respiratoryRate), HKQuantityType(.vo2Max),
    ]
    let sleep: Set<HKObjectType> = [HKCategoryType(.sleepAnalysis)]
    let birthDate: Set<HKObjectType> = [HKCharacteristicType(.dateOfBirth)]
    #expect(AppleHealthReadScope.heartRate.readTypes == [HKQuantityType(.heartRate)])
    #expect(AppleHealthReadScope.measurements.readTypes == measurements)
    #expect(AppleHealthReadScope.sleep.readTypes == sleep)
    #expect(AppleHealthReadScope.samples.readTypes == measurements.union(sleep))
    #expect(AppleHealthReadScope.dateOfBirth.readTypes == birthDate)
    #expect(AppleHealthReadScope.longevityProfile.readTypes == birthDate.union([HKCharacteristicType(.biologicalSex)]))
    #expect(AppleHealthReadScope.physicalEffort.readTypes == [HKQuantityType(.physicalEffort)])
    #expect(AppleHealthReadScope.all.readTypes == measurements.union(sleep).union(birthDate))
  }

  @Test func `the full catalog also covers the optional longevity types`() {
    let heartRateTypes: Set<HKSampleType> = [
      HKQuantityType(.heartRate),
      HKQuantityType(.restingHeartRate),
      HKQuantityType(.walkingHeartRateAverage),
      HKQuantityType(.heartRateVariabilitySDNN),
      HKQuantityType(.heartRateRecoveryOneMinute),
    ]
    let measurements = heartRateTypes.union([
      HKQuantityType(.oxygenSaturation), HKQuantityType(.respiratoryRate), HKQuantityType(.vo2Max),
      HKQuantityType(.physicalEffort),
    ])

    #expect(HealthKitTypes.heartRateTypes == heartRateTypes)
    #expect(HealthKitTypes.measurements == measurements)
    let others: Set<HKObjectType> = [
      HKCategoryType(.sleepAnalysis), HKCharacteristicType(.dateOfBirth), HKCharacteristicType(.biologicalSex),
    ]
    #expect(HealthKitTypes.all == others.union(measurements))
  }
}
