import AANModels
import CryptoKit
import Foundation

/// A single, replaceable preview. The actor serializes key creation, clearing and writes across windows.
public actor TodaySnapshotStore {
  public static let shared = TodaySnapshotStore(name: "today.snapshot.v1", directory: .cachesDirectory)

  private let name: String
  private let directory: URL
  private var lastStart: ContinuousClock.Instant?
  private var keyURL: URL {
    directory.appending(path: name + ".key")
  }

  init(name: String, directory: URL) {
    self.name = name
    self.directory = directory
  }

  public func read(now: Date, calendar: Calendar) throws -> TodayHealthSnapshot? {
    try Task.checkCancellation()
    guard let data = UserDefaults.standard.data(forKey: name) else {
      return nil
    }
    guard let key = try loadKey() else {
      // The OS can purge Caches. Restoring preferences alone must never restore health data.
      UserDefaults.standard.removeObject(forKey: name)
      return nil
    }
    do {
      return try decode(data, using: key).preview(now: now, calendar: calendar)
    } catch {
      UserDefaults.standard.removeObject(forKey: name)
      throw error
    }
  }

  public func replace(
    _ snapshot: TodayHealthSnapshot, asOf: Date, timeZone: TimeZone, started: ContinuousClock.Instant = .now
  ) throws {
    try Task.checkCancellation()
    // Compare the refresh start on the same actor as the write. Even a clear supersedes older windows.
    if let lastStart, started < lastStart {
      return
    }
    lastStart = started
    guard let next = try StoredTodaySnapshot(snapshot, asOf: asOf, timeZone: timeZone) else {
      try clear()
      return
    }

    let key = try loadKey() ?? createKey()
    if let data = UserDefaults.standard.data(forKey: name) {
      do {
        if try decode(data, using: key).matches(next) {
          return
        }
      } catch {
        // A manual refresh can be the first operation after corruption. Replace the invalid preview below.
        UserDefaults.standard.removeObject(forKey: name)
      }
    }

    let encoder = PropertyListEncoder()
    encoder.outputFormat = .binary
    let encoded = try encoder.encode(next)
    let sealed = try AES.GCM.seal(encoded, using: key)
    guard let data = sealed.combined else {
      throw CryptoKitError.incorrectParameterSize
    }
    try Task.checkCancellation()
    UserDefaults.standard.set(data, forKey: name)
  }

  private func decode(_ data: Data, using key: SymmetricKey) throws -> StoredTodaySnapshot {
    let box = try AES.GCM.SealedBox(combined: data)
    let encoded = try AES.GCM.open(box, using: key)
    return try PropertyListDecoder().decode(StoredTodaySnapshot.self, from: encoded)
  }

  /// Preferences can be backed up. Keep their random key only in the device's protected, disposable
  /// Caches directory and read it afresh so a locked device cannot use a key retained in memory.
  private func loadKey() throws -> SymmetricKey? {
    do {
      let bytes = try Data(contentsOf: keyURL)
      guard bytes.count == 32 else {
        return nil
      }
      return SymmetricKey(data: bytes)
    } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
      return nil
    }
  }

  private func createKey() throws -> SymmetricKey {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let key = SymmetricKey(size: .bits256)
    try key.withUnsafeBytes { bytes in
      try Data(bytes).write(to: keyURL, options: [.atomic, .completeFileProtection])
    }
    return key
  }

  private func clear() throws {
    UserDefaults.standard.removeObject(forKey: name)
    do {
      try FileManager.default.removeItem(at: keyURL)
    } catch let error as CocoaError where error.code == .fileNoSuchFile {
      // A missing key already invalidates any saved ciphertext.
    }
  }
}
