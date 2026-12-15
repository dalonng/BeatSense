import Foundation

struct ComparableHealthReference {
  let sourceIdentifier: String
  let deviceIdentifier: String?
  var period: Int?
  let duration: TimeInterval?
}
