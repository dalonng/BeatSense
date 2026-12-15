import SwiftUI

struct TodayHealthRefreshButton: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var rotation = Angle.zero
  @State private var isSpinning = false

  let model: TodayViewModel

  var body: some View {
    let isLoading = model.isLoading

    Button {
      guard !isSpinning else {
        return
      }
      isSpinning = !reduceMotion
      model.reload()
    } label: {
      // Keep the animated image in the toolbar's SwiftUI view hierarchy.
      Color.clear
        .frame(width: 24, height: 24)
        .overlay {
          Image(systemName: "arrow.clockwise")
            .rotationEffect(rotation)
        }
        .contentShape(.rect)
    }
    .accessibilityLabel(Text(.todayHealthRefresh))
    .accessibilityValue(Text(.todayHealthLoading), isEnabled: isLoading)
    .disabled(model.phase != .ready || isLoading || isSpinning)
    .onChange(of: model.showsRefreshIndicator && !reduceMotion, initial: true) { _, shouldSpin in
      if shouldSpin {
        isSpinning = true
      }
    }
    .task(id: isSpinning && !reduceMotion) {
      await spinWhileRefreshing()
    }
  }

  private func spinWhileRefreshing() async {
    guard !Task.isCancelled else {
      return
    }

    if isSpinning, !reduceMotion {
      repeat {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
          withAnimation(.linear(duration: 0.6), completionCriteria: .removed) {
            rotation.degrees += 360
          } completion: {
            continuation.resume()
          }
        }
        guard !Task.isCancelled else {
          return
        }
      } while model.isLoading
    }

    withAnimation(nil) {
      rotation = .zero
    }
    isSpinning = false
  }
}
