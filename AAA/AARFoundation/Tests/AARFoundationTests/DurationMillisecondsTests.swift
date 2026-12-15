import AARFoundation
import Testing

@Test func `milliseconds retain submillisecond precision across whole seconds`() {
  let elapsed = Duration.seconds(1) + .microseconds(500)
  #expect(elapsed.millisecondsValue == 1000.5)
  #expect(Duration.microseconds(-250).millisecondsValue == -0.25)
  #expect(Duration.zero.millisecondsValue == 0)
}
