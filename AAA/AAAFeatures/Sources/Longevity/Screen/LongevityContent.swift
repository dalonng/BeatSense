import AACUseCases
import AAGComponents
import AAODesignSystem
import SwiftUI
import UIKit

struct LongevityContent: View {
  @Environment(\.locale) private var locale
  @ScaledMetric(relativeTo: .title3) private var iconSize = 40.0

  let model: LongevityViewModel
  let recommendedSleepHours: ClosedRange<Int>?
  let requesting: ReadLongevity.Access?
  let requestAccess: (ReadLongevity.Access) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: AppSpacing.xlarge) {
      VStack(alignment: .leading, spacing: AppSpacing.medium) {
        heading(.longevityFitnessAge, symbol: "heart.fill", tint: .red)
        FitnessAgeCard(actualAge: actualAge) {
          VStack(alignment: .leading, spacing: AppSpacing.tiny) {
            ageContent
          }
          .tint(.white)
        }
      }

      VStack(alignment: .leading, spacing: AppSpacing.medium) {
        heading(.longevityTrends, symbol: "hourglass", tint: .purple)
        VStack(alignment: .leading, spacing: AppSpacing.regular) {
          Text(.longevityComparison)
            .font(.subheadline)
            .foregroundStyle(AppColors.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
          Divider()
          row(.sleep(recommendedHours: recommendedSleepHours), model.sleep, section: .sleep)
          Divider()
          LongevityTrendRow(
            metric: .regularity, trend: model.regularity, isCheckingCache: model.checkingCache.contains(.sleep)
          )
          Divider()
          row(.points, model.heartPoints, section: .heartPoints)
          Divider()
          row(.restingHeartRate, model.restingHeartRate, section: .restingHeartRate)
          Divider()
          row(.fitness, model.fitness, section: .fitness)
        }
        .healthCardContent()
      }
      if needsSettings {
        VStack(alignment: .leading, spacing: AppSpacing.tiny) {
          Text(.longevityMissingAccess)
            .font(.footnote)
            .foregroundStyle(AppColors.secondaryText)
          if let settings = URL(string: UIApplication.openSettingsURLString) {
            Link(.onboardingOpenSettings, destination: settings)
              .frame(minHeight: 44)
          }
        }
      }
      explanation
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var actualAge: Int? {
    guard case let .estimate(_, actual) = model.age else {
      return nil
    }
    return actual
  }

  private var needsSettings: Bool {
    model.age == .profileMissing || [model.sleep, model.restingHeartRate, model.fitness, model.heartPoints]
      .contains(.summary(recent: nil, previous: nil))
  }

  private func heading(_ title: LocalizedStringResource, symbol: String, tint: Color) -> some View {
    HStack(spacing: AppSpacing.xsmall) {
      Image(systemName: symbol)
        .font(.title3.bold())
        .foregroundStyle(.white)
        .frame(width: iconSize, height: iconSize)
        .background(tint.gradient, in: .rect(cornerRadius: iconSize / 3))
        .accessibilityHidden(true)
      Text(title)
        .font(.title3.weight(.medium))
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)
    }
  }

  @ViewBuilder private var ageContent: some View {
    switch model.age {
    case nil:
      LongevityLoading(isCheckingCache: model.checkingCache.contains(.fitness))
    case .needsAuthorization:
      Text(.longevityProfilePrompt)
        .font(.subheadline)
      accessButton(.profile, title: .longevityProfileButton)
    case .failed:
      Text(.longevityFailed)
      retryButton(.fitness)
    case .profileMissing:
      Text(.longevityProfileMissing)
    case .outsideRange:
      Text(.longevityOutsideRange)
    case .insufficient:
      Text(.longevityNeedFitness)
    case let .estimate(estimate, actual):
      VStack(alignment: .leading, spacing: AppSpacing.tiny) {
        let formatted = switch estimate {
        case let .atMost(years): "≤" + years.formatted(.number.locale(locale))
        case let .atLeast(years): "≥" + years.formatted(.number.locale(locale))
        case let .years(years): years.formatted(.number.locale(locale))
        }
        Text(.longevityAge(formatted))
          .font(.largeTitle.bold().monospacedDigit())
        if let comparison = LongevityComparison.fitnessAge(estimate, actual: actual) {
          ageStatus(comparison)
        }
        Text(.longevityActualAge(actual.formatted(.number.locale(locale))))
          .font(.subheadline)
      }
      .accessibilityElement(children: .combine)
    }
  }

  private func ageStatus(_ comparison: LongevityComparison) -> some View {
    let tint = comparison.assessment.tint
    return HStack(spacing: AppSpacing.tiny) {
      Image(systemName: comparison.symbol)
        .accessibilityHidden(true)
      Text(comparison.ageLabel)
        .fixedSize(horizontal: false, vertical: true)
    }
    .font(.subheadline.bold())
    .foregroundStyle(tint.mix(with: .black, by: 0.5))
    .padding(.horizontal, AppPadding.small)
    .padding(.vertical, AppPadding.tiny)
    .background(tint.mix(with: .white, by: 0.66), in: .rect(cornerRadius: 10))
  }

  private func row(
    _ metric: LongevityTrendRow.Metric, _ trend: ReadLongevity.Trend?, section: ReadLongevity.Section
  ) -> some View {
    VStack(alignment: .leading, spacing: AppSpacing.small) {
      LongevityTrendRow(metric: metric, trend: trend, isCheckingCache: model.checkingCache.contains(section))
      if trend == .needsAuthorization {
        accessButton(.effort, title: .longevityEffortButton)
      } else if trend == .failed {
        retryButton(section)
      }
    }
  }

  private func accessButton(_ access: ReadLongevity.Access, title: LocalizedStringResource) -> some View {
    Button {
      requestAccess(access)
    } label: {
      Text(title)
        .font(.subheadline.weight(.semibold))
        .fixedSize(horizontal: false, vertical: true)
        .frame(minHeight: 30)
    }
    .buttonStyle(.bordered)
    .disabled(requesting != nil || model.pending[access == .profile ? .fitness : .heartPoints] != nil)
  }

  private func retryButton(_ section: ReadLongevity.Section) -> some View {
    Button(.onboardingRetry) { model.retry(section) }
      .buttonStyle(.bordered)
      .disabled(model.pending[section] != nil)
  }

  private func minimumDays(_ coverage: ReadLongevity.Coverage) -> String {
    ReadLongevity.Period.allCases.map {
      coverage.minimumDays(for: $0).formatted(.number.locale(locale))
    }.joined(separator: "/")
  }

  private var explanation: some View {
    VStack(alignment: .leading, spacing: AppSpacing.small) {
      DisclosureGroup {
        VStack(alignment: .leading, spacing: AppSpacing.small) {
          Text(.longevityAgeMethod)
          Text(.longevityTrendMethod)
          Text(.longevityMinimumDays(
            minimumDays(.daily), minimumDays(.sleepRegularity), minimumDays(.cardioFitness)
          ))
          Text(.longevityTrendGuide)
          Text(.longevityPointsMethod)
          if let url = URL(string: "https://support.google.com/fit/answer/7619539") {
            sourceLink(.longevityPointsSource, url)
          }
        }
        .padding(.top, AppPadding.small)
      } label: {
        Text(.longevityMethod)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(AppColors.primaryText)
          .frame(minHeight: 44)
      }
      Text(.longevityDisclaimer)
      if let url = model.source {
        sourceLink(.longevityFriend, url)
      }
    }
    .font(.footnote)
    .foregroundStyle(AppColors.secondaryText)
    .fixedSize(horizontal: false, vertical: true)
  }

  private func sourceLink(_ title: LocalizedStringResource, _ url: URL) -> some View {
    Link(destination: url) {
      Label(title, systemImage: "arrow.up.right")
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .foregroundStyle(AppColors.link)
    }
    .font(.subheadline)
  }
}

struct LongevityLoading: View {
  let isCheckingCache: Bool

  var body: some View {
    if isCheckingCache {
      Text(verbatim: "—")
        .accessibilityLabel(Text(.longevityLoading))
    } else {
      ProgressView(.longevityLoading)
    }
  }
}
