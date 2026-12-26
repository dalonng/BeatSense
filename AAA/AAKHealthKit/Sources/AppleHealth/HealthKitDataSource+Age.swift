import AANModels
import Foundation
import HealthKit

extension HealthKitDataSource {
  func ageInMonths(asOf date: Date, timeZone: TimeZone) throws -> Int? {
    try readCharacteristic { store in
      HealthKitRequest.record(.dateOfBirth, target: .dateOfBirth)
      return try Self.ageInMonths(born: store.dateOfBirthComponents(), asOf: date, timeZone: timeZone)
    }
  }

  func referenceSex() throws -> FitnessReferenceSex? {
    try readCharacteristic { store in
      HealthKitRequest.record(.biologicalSex, target: .biologicalSex)
      return try Self.referenceSex(for: store.biologicalSex().biologicalSex)
    }
  }

  static func referenceSex(for sex: HKBiologicalSex) -> FitnessReferenceSex? {
    switch sex {
    case .male: .male
    case .female: .female
    case .notSet, .other: nil
    @unknown default: nil
    }
  }

  private func readCharacteristic<Value>(_ read: (HKHealthStore) throws -> Value?) throws -> Value? {
    let store = try availableSession().store
    do {
      let result = try read(store)
      try Task.checkCancellation()
      return result
    } catch {
      try Task.checkCancellation()
      switch (error as? HKError)?.code {
      case .errorNoData, .errorAuthorizationDenied, .errorAuthorizationNotDetermined:
        return nil
      default:
        throw Self.serviceError(for: error, fallback: .queryFailed)
      }
    }
  }

  static func ageInMonths(born components: DateComponents, asOf date: Date, timeZone: TimeZone) -> Int? {
    guard let year = components.year, year > 0, let month = components.month, let day = components.day else {
      return nil
    }
    // HealthKit supplies a Gregorian civil date. Ignore any embedded time zone when comparing birthdays.
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let birthday = DateComponents(year: year, month: month, day: day)
    guard birthday.isValidDate(in: calendar), let birth = calendar.date(from: birthday), birth <= date else {
      return nil
    }
    return calendar.dateComponents([.month], from: birth, to: date).month
  }
}
