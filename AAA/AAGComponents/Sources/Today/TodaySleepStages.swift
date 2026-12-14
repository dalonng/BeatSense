import AANModels
import AAODesignSystem
import SwiftUI

public struct TodaySleepStages: View {
  private let stageDurations: [SleepSample.State: TimeInterval]

  public init(stageDurations: [SleepSample.State: TimeInterval]) {
    self.stageDurations = stageDurations
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: AppSpacing.small) {
      stage(.awake)
      if let seconds = stageDurations[.asleep], seconds > 30 * 60 {
        SleepStageRow(state: .asleep, seconds: seconds)
      }
      if stageDurations[.rem] != nil || stageDurations[.core] != nil || stageDurations[.deep] != nil {
        stage(.rem)
        stage(.core)
        stage(.deep)
      } else {
        Text(.todaySleepStageUnavailable)
          .foregroundStyle(AppColors.secondaryText)
      }
    }
    .font(.subheadline)
  }

  @ViewBuilder private func stage(_ state: SleepSample.State) -> some View {
    if let seconds = stageDurations[state] {
      SleepStageRow(state: state, seconds: seconds)
    }
  }
}

extension SleepSample.State {
  var title: LocalizedStringResource {
    switch self {
    case .awake: .todaySleepStageAwake
    case .asleep: .todaySleepStageUnspecified
    case .rem: .todaySleepStageRem
    case .core: .todaySleepStageCore
    case .deep: .todaySleepStageDeep
    }
  }

  var color: Color {
    switch self {
    case .awake: .orange
    case .asleep: .secondary
    case .rem: .cyan
    case .core: .blue
    case .deep: .indigo
    }
  }
}

struct SleepStageRow: View {
  let state: SleepSample.State
  let seconds: TimeInterval

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: AppSpacing.small) {
      Circle()
        .fill(state.color)
        .frame(width: 8, height: 8)
        .alignmentGuide(.firstTextBaseline) { $0[.bottom] }
        .accessibilityHidden(true)
      ViewThatFits(in: .horizontal) {
        HStack(alignment: .firstTextBaseline) {
          Text(state.title).fixedSize()
          Spacer(minLength: AppSpacing.small)
          duration(width: .abbreviated).fixedSize()
        }
        VStack(alignment: .leading, spacing: AppSpacing.micro) {
          Text(state.title)
          duration(width: .abbreviated)
        }
      }
    }
    .monospacedDigit()
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(state.title))
    .accessibilityValue(duration(width: .wide))
  }

  private func duration(width: Duration.UnitsFormatStyle.UnitWidth) -> Text {
    if seconds < 60 {
      return Text(.todaySleepStageUnderMinute)
    }
    return Text(Duration.seconds(seconds), format: .units(allowed: [.hours, .minutes], width: width))
  }
}
