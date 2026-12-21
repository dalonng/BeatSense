@testable import AACUseCases
import Testing

struct PrepareHealthReadTests {
  @Test func `cancelled access checks neither present a sheet nor open the app`() async {
    await withTaskGroup(of: Void.self) { group in
      group.cancelAll()
      group.addTask {
        let prepare = PrepareHealthRead()
        #expect(await prepare() == .cancelled)
        #expect(await prepare(requestAccess: true) == .cancelled)
      }
    }
  }
}
