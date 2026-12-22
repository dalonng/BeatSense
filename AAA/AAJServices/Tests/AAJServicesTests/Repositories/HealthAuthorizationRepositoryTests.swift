@testable import AAJServices
import AAKHealthKit
import Testing

struct HealthAuthorizationRepositoryTests {
  @Test func `authorization scopes never expand the requested sample types`() {
    #expect(HealthReadScope.heartRate.appleHealthScope == .heartRate)
    #expect(HealthReadScope.measurements.appleHealthScope == .measurements)
    #expect(HealthReadScope.sleep.appleHealthScope == .sleep)
    #expect(HealthReadScope.samples.appleHealthScope == .samples)
    #expect(HealthReadScope.dateOfBirth.appleHealthScope == .dateOfBirth)
    #expect(HealthReadScope.longevityProfile.appleHealthScope == .longevityProfile)
    #expect(HealthReadScope.physicalEffort.appleHealthScope == .physicalEffort)
    #expect(HealthReadScope.all.appleHealthScope == .all)
  }

  @Test func `unavailable and restricted access remain distinguishable from a failed request`() {
    typealias Failure = HealthAuthorizationRepository.Failure
    #expect(Failure(.unavailable) == .unavailable)
    #expect(Failure(.restricted) == .restricted)
    #expect(Failure(.authorizationFailed) == .authorizationFailed)
    #expect(Failure(.queryFailed) == .authorizationFailed)
  }

  @Test func `cancelled checks and requests never open the system authorization sheet`() async {
    let repository = HealthAuthorizationRepository()
    await withTaskGroup(of: Void.self) { group in
      group.cancelAll()
      group.addTask {
        await #expect(throws: CancellationError.self) {
          try await repository.hasReadAccess()
        }
        await #expect(throws: CancellationError.self) {
          try await repository.needsAuthorizationRequest(for: .measurements)
        }
        await #expect(throws: CancellationError.self) {
          try await repository.requestReadAuthorization(for: .sleep)
        }
      }
    }
  }
}
