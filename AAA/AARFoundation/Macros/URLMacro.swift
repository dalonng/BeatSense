import Foundation
import SwiftParser
import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros

public enum URLMacro: ExpressionMacro {
  public static func expansion(
    of node: some FreestandingMacroExpansionSyntax,
    in _: some MacroExpansionContext
  ) throws -> ExprSyntax {
    guard let literal = node.arguments.first?.expression.as(StringLiteralExprSyntax.self),
          let value = literal.representedLiteralValue
    else {
      throw MacroExpansionErrorMessage("#url requires a string literal without interpolation")
    }

    guard let url = URL(string: value, encodingInvalidCharacters: false), let scheme = url.scheme else {
      throw MacroExpansionErrorMessage("#url requires a valid absolute URL")
    }

    if ["http", "https"].contains(scheme.lowercased()), url.host()?.isEmpty != false {
      throw MacroExpansionErrorMessage("#url requires a host for an HTTP or HTTPS URL")
    }

    return ".init(string: \(literal.trimmed), encodingInvalidCharacters: false)!"
  }
}
