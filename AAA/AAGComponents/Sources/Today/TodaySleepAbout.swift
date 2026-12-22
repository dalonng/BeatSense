import AANModels
import AAODesignSystem
import SwiftUI

public struct TodaySleepAbout<Access: View>: View {
  private let recommendations: SleepDurationRecommendations
  private let recommendation: SleepDurationRecommendation
  private let usesAdultDefault: Bool
  private let position: SleepDurationRecommendation.Position?
  private let access: Access

  public init(
    recommendations: SleepDurationRecommendations,
    recommendation: SleepDurationRecommendation,
    usesAdultDefault: Bool,
    position: SleepDurationRecommendation.Position?,
    @ViewBuilder access: () -> Access
  ) {
    self.recommendations = recommendations
    self.recommendation = recommendation
    self.usesAdultDefault = usesAdultDefault
    self.position = position
    self.access = access()
  }

  public var body: some View {
    HealthAboutCard(
      title: .todaySleepRecommendationTitle,
      source: recommendations.source.url,
      sourceTitle: .todaySleepRecommendationSource
    ) {
      VStack(alignment: .leading, spacing: AppSpacing.medium) {
        VStack(alignment: .leading, spacing: AppSpacing.tiny) {
          Text(recommendation.hoursLabel)
            .font(.title2.weight(.semibold).monospacedDigit())
          Text(usesAdultDefault ? .todaySleepRecommendationDefault : recommendation.ageLabel)
            .font(.subheadline)
            .foregroundStyle(AppColors.secondaryText)
        }
        .accessibilityElement(children: .combine)
        access
        if let position {
          comparison(position)
            .font(.subheadline.weight(.medium))
          Text(.todaySleepRecommendationScope)
            .font(.footnote)
            .foregroundStyle(AppColors.secondaryText)
        }
        Divider()
        Text(.todaySleepRecommendationSummary)
          .font(.subheadline)
        DisclosureGroup {
          ForEach(recommendations.all, id: \.self) { range in
            ageRow(range)
          }
          .font(.subheadline.monospacedDigit())
          .padding(.vertical, AppPadding.tiny)
        } label: {
          Text(.todaySleepRecommendationAllAges)
        }
      }
      .fixedSize(horizontal: false, vertical: true)
      .tint(AppColors.tint)
    }
    .tint(.teal)
  }

  @ViewBuilder private func comparison(_ position: SleepDurationRecommendation.Position) -> some View {
    switch position {
    case .below:
      Label {
        Text(.todaySleepRecommendationBelow)
      } icon: {
        Image(systemName: "exclamationmark.circle.fill")
          .foregroundStyle(AppColors.warning)
      }
    case .within:
      Label(.todaySleepRecommendationWithin, systemImage: "checkmark")
    case .above:
      Label(.todaySleepRecommendationAbove, systemImage: "arrow.up.circle")
    }
  }

  private func ageRow(_ range: SleepDurationRecommendation) -> some View {
    ViewThatFits(in: .horizontal) {
      HStack(alignment: .firstTextBaseline) {
        Text(range.ageLabel).fixedSize()
        Spacer(minLength: AppSpacing.small)
        Text(range.hoursLabel).fixedSize()
      }
      VStack(alignment: .leading, spacing: AppSpacing.micro) {
        Text(range.ageLabel)
        Text(range.hoursLabel)
      }
    }
    .fontWeight(range == recommendation ? .semibold : .regular)
    .accessibilityElement(children: .combine)
  }
}

private extension SleepDurationRecommendation {
  var hoursLabel: LocalizedStringResource {
    .todaySleepRecommendationHours(hours.lowerBound, hours.upperBound)
  }

  var ageLabel: LocalizedStringResource {
    switch age {
    case let .months(range): .todaySleepRecommendationMonths(range.lowerBound, range.upperBound)
    case let .years(range): .todaySleepRecommendationYears(range.lowerBound, range.upperBound)
    case let .yearsAndOlder(years): .todaySleepRecommendationOlder(years)
    }
  }
}
