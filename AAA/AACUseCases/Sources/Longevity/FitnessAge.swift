import AANModels
import Foundation

public enum FitnessAge: Equatable, Sendable {
  case atMost(Int), years(Int), atLeast(Int)

  static let ageRange = 20 ... 89
  static let minimumDays = 3

  private static let reference = ResolveHealthReference.load("fitness-age", as: FitnessAgeDocument.self) {
    try $0.validated()
  }

  public static var source: URL? {
    reference?.source.url
  }

  /// FRIEND 2022, Table 3, treadmill CPX (RER ≥ 1.0) reports sex-specific measured VO₂peak medians.
  /// BeatSense interpolates a VO₂ Max estimate between decade centers for fitness comparisons only.
  /// This cannot predict cardiac risk. Values 24 and 85 are bounds (≤24 and ≥85).
  static func estimate(vo2Max: Double, sex: FitnessReferenceSex, age: Int) -> Self? {
    guard ageRange.contains(age), TodayHealthMetric.vo2Max.isValidMeasurementValue(vo2Max), let reference else {
      return nil
    }
    let medians = switch sex {
    case .male: reference.male
    case .female: reference.female
    }
    if vo2Max > medians[0] {
      return .atMost(24)
    }
    for index in medians.indices.dropFirst() where vo2Max > medians[index] {
      let higher = medians[index - 1]
      let fraction = (higher - vo2Max) / (higher - medians[index])
      let years = 24.5 + 10 * (Double(index - 1) + fraction)
      return .years(min(84, Int(years.rounded())))
    }
    return .atLeast(85)
  }
}

struct FitnessAgeDocument: Decodable {
  struct Reference: Sendable {
    let source: HealthReferenceSource
    let male: [Double]
    let female: [Double]
  }

  private struct AgeGroup: Decodable {
    let minAge: Int
    let maxAge: Int
    let male: Double
    let female: Double
  }

  private let schemaVersion: Int
  private let version: Int
  private let metric: String
  private let unit: String
  private let sourceURL: URL
  private let ageGroups: [AgeGroup]

  func validated() throws -> Reference {
    typealias ValidationError = HealthReferenceDocument.ValidationError
    let source = try HealthReferenceDocument.validatedSource(
      schemaVersion: schemaVersion, version: version, sourceURL: sourceURL
    )
    guard metric == "treadmillVO2PeakP50", unit == "mL/kg/min" else {
      throw ValidationError.unexpectedMetric
    }
    guard ageGroups.count == 7 else {
      throw ValidationError.invalidAgeGroups
    }
    for (index, group) in ageGroups.enumerated() {
      let start = 20 + index * 10
      guard group.minAge == start, group.maxAge == start + 9,
            TodayHealthMetric.vo2Max.isValidMeasurementValue(group.male),
            TodayHealthMetric.vo2Max.isValidMeasurementValue(group.female),
            index == 0 || (ageGroups[index - 1].male > group.male && ageGroups[index - 1].female > group.female)
      else {
        throw ValidationError.invalidAgeGroups
      }
    }
    return Reference(source: source, male: ageGroups.map(\.male), female: ageGroups.map(\.female))
  }
}
