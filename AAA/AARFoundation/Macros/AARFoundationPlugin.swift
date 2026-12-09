import SwiftCompilerPlugin
import SwiftSyntaxMacros

@main
struct AARFoundationPlugin: CompilerPlugin {
  let providingMacros: [any Macro.Type] = [URLMacro.self]
}
