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
        Text(.todayBaselineBuilding)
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
    .accessibilityValue(Text(.todayBaselineBuilding))
  }

  private var explanation: some View {
    VStack(alignment: .leading, spacing: AppSpacing.small) {
      Text(title)
        .font(.headline)
        .accessibilityAddTraits(.isHeader)
      Text(rules)
        .font(.subheadline)
    }
    .foregroundStyle(.primary)
    .multilineTextAlignment(.leading)
  }

  private var title: LocalizedStringResource {
    metric == .heartRateVariability ? .todayBaselineHrvRulesTitle : .todayBaselineRestingRulesTitle
  }

  private var rules: LocalizedStringResource {
    let minimum = PersonalHealthBaseline.minimumValidDays
    let window = PersonalHealthBaseline.historyDays
    return metric == .heartRateVariability ?
      .todayBaselineHrvRules(minimum, window) : .todayBaselineRestingRules(minimum, window)
  }
}
