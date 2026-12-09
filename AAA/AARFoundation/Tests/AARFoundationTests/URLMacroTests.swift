import AARFoundation
import Testing

@Test func `URL macro preserves an encoded absolute URL`() {
  let url = #url("https://example.com/hello%20world?value=swift#macros")

  #expect(url.absoluteString == "https://example.com/hello%20world?value=swift#macros")
}

@Test func `URL macro validates the decoded string literal`() {
  let url = #url("https://example.com/\u{61}")

  #expect(url.absoluteString == "https://example.com/a")
}
