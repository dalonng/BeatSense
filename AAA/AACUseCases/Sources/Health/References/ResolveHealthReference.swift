import AANModels
import AARFoundation
import Foundation

public struct ResolveHealthReference: Sendable {
  public init() {}

  /// The signed resources cannot change while the process is running. First access does I/O off the main actor.
  @concurrent public func callAsFunction() async -> HealthReferenceProfile {
    Self.bundled
  }

  private static let bundled = HealthReferenceProfile(
    ranges: [
      load("blood-oxygen", as: HealthReferenceDocument.self) { try $0.measurement(for: .bloodOxygen) },
      load("respiratory-rate", as: HealthReferenceDocument.self) { try $0.measurement(for: .respiratoryRate) },
      load("resting-heart-rate", as: HealthReferenceDocument.self) { try $0.measurement(for: .restingHeartRate) },
    ].compactMap(\.self),
    sleep: load("sleep-duration", as: HealthReferenceDocument.self) { try $0.sleepRecommendations() }
  )

  static func load<Document: Decodable, Value>(
    _ name: String,
    as documentType: Document.Type,
    transform: (Document) throws -> Value
  ) -> Value? {
    do {
      guard let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "HealthReferences")
      else {
        throw CocoaError(.fileNoSuchFile)
      }
      let document = try JSONDecoder().decode(documentType, from: Data(contentsOf: url))
      return try transform(document)
    } catch {
      // A broken document disables only its own guidance. No measurements are involved in decoding.
      let reason = (error as? HealthReferenceDocument.ValidationError).map { String(describing: $0) }
        ?? "\(type(of: error)) code \((error as NSError).code)"
      AppLogging.logger(category: "HealthReferences")
        .error("Unavailable reference \(name), \(reason).")
      return nil
    }
  }
}
