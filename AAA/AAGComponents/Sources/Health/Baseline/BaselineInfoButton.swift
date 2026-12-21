import AANModels
import AAODesignSystem
import SwiftUI

public struct BaselineInfoButton: View {
  @State private var showsRules = false
  private let metric: TodayHealthMetric

  public init(metric: TodayHealthMetric) {
    self.metric = metric
  }

  public var body: some View {
    Button {
      showsRules = true
    } label: {
      HStack(alignment: .firstTextBaseline, spacing: AppSpacing.tiny) {
        Text(buildingLabel)
          .font(.footnote.weight(.medium))
          .foregroundStyle(AppColors.secondaryText)
          .multilineTextAlignment(.leading)
          .fixedSize(horizontal: false, vertical: true)
        Image(systemName: "info.circle")
          .font(.subheadline)
          .foregroundStyle(.tint)
          .accessibilityHidden(true)
          .popover(isPresented: $showsRules) {
            ViewThatFits(in: .vertical) {
              explanation.fixedSize(horizontal: false, vertical: true)
              ScrollView { explanation }
            }
            .frame(idealWidth: 288, maxWidth: 320, maxHeight: 380)
            .padding(AppPadding.regular)
            .presentationCompactAdaptation(.popover)
          }
      }
      .frame(minHeight: 44)
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .tint(metric.tintColor)
    .accessibilityLabel(Text(title))
    .accessibilityValue(Text(buildingLabel))
  }

  private var explanation: some View {
    VStack(alignment: .leading, spacing: AppSpacing.small) {
      Text(title)
        .font(.headline)
        .accessibilityAddTraits(.isHeader)
      Text(.todayBaselineWindowSelection)
      VStack(alignment: .leading, spacing: AppSpacing.tiny) {
        ForEach(PersonalHealthBaseline.Window.allCases, id: \.self) { window in
          Text(.todayBaselineWindowRequirement(window.minimumValidDays, window.rawValue))
        }
      }
      .fontWeight(.medium)
      Text(metric == .heartRateVariability ? .todayBaselineHrvRules : .todayBaselineRestingRules)
    }
    .font(.subheadline)
    .foregroundStyle(.primary)
    .multilineTextAlignment(.leading)
  }

  private var buildingLabel: LocalizedStringResource {
    metric == .heartRateVariability ? .todayBaselineHrvBuilding : .todayBaselineBuilding
  }

  private var title: LocalizedStringResource {
    metric == .heartRateVariability ? .todayBaselineHrvRulesTitle : .todayBaselineRestingRulesTitle
  }
}
