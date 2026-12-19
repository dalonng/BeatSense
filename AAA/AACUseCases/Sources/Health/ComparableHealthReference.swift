import Foundation

struct ComparableHealthReference {
  let sourceIdentifier: String
  let deviceIdentifier: String?
  let period: Int?
  let duration: TimeInterval?
}
