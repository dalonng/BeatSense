import Foundation
import HealthKit

extension HealthKitDataSource {
  func ageInMonths(asOf date: Date, timeZone: TimeZone) throws -> Int? {
    let store = try availableSession().store
    do {
      let birthDate = try store.dateOfBirthComponents()
      try Task.checkCancellation()
      return Self.ageInMonths(born: birthDate, asOf: date, timeZone: timeZone)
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
