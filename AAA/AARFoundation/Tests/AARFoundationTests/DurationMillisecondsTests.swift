import AARFoundation
import Testing

@Test func `milliseconds retain submillisecond precision across whole seconds`() {
  let elapsed = Duration.seconds(1) + .microseconds(500)
  #expect(elapsed.millisecondsValue == 1000.5)
  #expect(Duration.microseconds(-250).millisecondsValue == -0.25)
  #expect(Duration.zero.millisecondsValue == 0)
}

@Test func `performance logs round milliseconds to two decimal places`() {
  #expect(Duration.zero.logMilliseconds == "0.00")
  #expect(Duration.microseconds(1256).logMilliseconds == "1.26")
  #expect(Duration.microseconds(-250).logMilliseconds == "-0.25")
  #expect((Duration.seconds(1) + .microseconds(500)).logMilliseconds == "1000.50")
}
