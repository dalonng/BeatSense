import AANModels
import Foundation

/// Bundle format only. Convert to domain values before publishing any part of a document.
struct HealthReferenceDocument: Decodable {
  enum ValidationError: Error {
    case unsupportedVersion, invalidSource, unexpectedMetric, invalidRange, invalidAgeGroups
  }

  private struct Bounds: Decodable {
    let lower: Int
    let upper: Int

    func validated() throws -> ClosedRange<Int> {
      guard lower > 0, lower <= upper else {
        throw ValidationError.invalidRange
      }
      return lower ... upper
    }
  }

  private enum AgeUnit: String, Decodable { case months, years }

  private struct AgeGroup: Decodable {
    let ageUnit: AgeUnit
    let minAge: UInt16
    let maxAge: UInt16?
    let hours: Bounds
    let adultDefault: Bool?

    func recommendation() throws -> SleepDurationRecommendation {
      let age: SleepDurationRecommendation.Age
      switch (ageUnit, maxAge) {
      case let (.months, .some(end)) where minAge <= end: age = .months(Int(minAge) ... Int(end))
      case let (.years, .some(end)) where minAge <= end: age = .years(Int(minAge) ... Int(end))
      case (.years, nil): age = .yearsAndOlder(Int(minAge))
      default: throw ValidationError.invalidAgeGroups
      }
      guard hours.upper <= 24 else {
        throw ValidationError.invalidRange
      }
      return try SleepDurationRecommendation(age: age, hours: hours.validated())
    }
  }

  private let schemaVersion: Int
  private let version: Int
  private let sourceURL: URL
  private let metric: String
  private let unit: String
  private let range: Bounds?
  private let ageGroups: [AgeGroup]?

  private func source() throws -> HealthReferenceSource {
    try Self.validatedSource(schemaVersion: schemaVersion, version: version, sourceURL: sourceURL)
  }

  static func validatedSource(schemaVersion: Int, version: Int, sourceURL: URL) throws -> HealthReferenceSource {
    guard schemaVersion == 1, version > 0 else {
      throw ValidationError.unsupportedVersion
    }
    guard sourceURL.scheme == "https", sourceURL.host()?.isEmpty == false,
          sourceURL.user() == nil, sourceURL.password() == nil
    else {
      throw ValidationError.invalidSource
    }
    return HealthReferenceSource(url: sourceURL, version: version)
  }

  func measurement(for expected: TodayHealthMetric) throws -> HealthReferenceRange {
    guard metric == expected.rawValue, let range, ageGroups == nil else {
      throw ValidationError.unexpectedMetric
    }
    switch (expected, unit) {
    case (.bloodOxygen, "percent"):
      guard range.upper <= 100 else {
        throw ValidationError.invalidRange
      }
    case (.respiratoryRate, "breathsPerMinute"), (.restingHeartRate, "beatsPerMinute"):
      break
    default:
      throw ValidationError.unexpectedMetric
    }
    return try HealthReferenceRange(metric: expected, bounds: range.validated(), source: source())
  }

  func sleepRecommendations() throws -> SleepDurationRecommendations {
    guard metric == "sleepDuration", unit == "hours", let ageGroups, range == nil else {
      throw ValidationError.unexpectedMetric
    }
    var rows: [SleepDurationRecommendation] = []
    var adult: SleepDurationRecommendation?
    // Check adjacency in completed months, including the transition from months to years.
    var nextMonth: Int? = 0
    for group in ageGroups {
      let scale = group.ageUnit == .months ? 1 : 12
      guard nextMonth == Int(group.minAge) * scale else {
        throw ValidationError.invalidAgeGroups
      }
      nextMonth = group.maxAge.map { (Int($0) + 1) * scale }
      let row = try group.recommendation()
      if group.adultDefault == true {
        guard adult == nil, group.ageUnit == .years else {
          throw ValidationError.invalidAgeGroups
        }
        adult = row
      }
      rows.append(row)
    }
    guard nextMonth == nil, let adult else {
      throw ValidationError.invalidAgeGroups
    }
    return try SleepDurationRecommendations(all: rows, adult: adult, source: source())
  }
}
