import Foundation

/// Creates a URL from a non-interpolated absolute URL literal validated at compile time.
@freestanding(expression)
public macro url(_ value: String) -> URL = #externalMacro(module: "AARFoundationMacros", type: "URLMacro")
