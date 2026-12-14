/// Existing installations use unprefixed keys for the foreground sync. Older pages
/// must never advance those anchors or take the place of an unfinished recent import.
public enum HistorySyncScope: Sendable {
  case recent
  case older

  func key(for type: String) -> String {
    switch self {
    case .recent: type
    case .older: "older/" + type
    }
  }
}
