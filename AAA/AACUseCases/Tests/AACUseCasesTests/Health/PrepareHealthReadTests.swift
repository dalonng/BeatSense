@testable import AACUseCases
import AAJServices
import Testing

struct PrepareHealthReadTests {
  @Test func `only explicit measurement connections request access during the measurement pass`() {
    typealias Request = RefreshHealthHistory.Request
    #expect(Request.automatic.measurementAuthorization == nil)
    #expect(Request.refresh.measurementAuthorization == nil)
    #expect(Request.connect(.sleep).measurementAuthorization == nil)
    #expect(Request.connect(.measurements).measurementAuthorization == .measurements)
    #expect(Request.connect(.all).measurementAuthorization == .all)
    #expect(Request.connect(.heartRate).measurementAuthorization == .heartRate)
  }

  @Test func `cancelling a refresh does not prompt for a connection`() async {
    await withTaskGroup(of: Void.self) { group in
      group.cancelAll()
      group.addTask {
        let prepare = PrepareHealthRead()
        #expect(await prepare(requesting: nil) == .cancelled)
        #expect(await prepare(requesting: .all) == .cancelled)
      }
    }
  }
}
