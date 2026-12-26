import SwiftUI

struct LaunchScreen: View {
  var body: some View {
    Color("LaunchBackground", bundle: .main)
      .overlay { Image(decorative: "LaunchMark", bundle: .main) }
      .ignoresSafeArea()
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text(verbatim: "BeatSense"))
  }
}
