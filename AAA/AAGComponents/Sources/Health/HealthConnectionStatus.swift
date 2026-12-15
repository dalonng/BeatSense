import Foundation

public enum HealthConnectionStatus {
  case loading(LocalizedStringResource)
  case needsConnection(description: LocalizedStringResource, connect: @MainActor () -> Void)
  case unavailable
  case restricted
  case failed(retry: @MainActor () -> Void)
}
