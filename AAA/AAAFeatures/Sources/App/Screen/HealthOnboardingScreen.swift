import AACUseCases
import AAODesignSystem
import SwiftUI
import UIKit

struct HealthOnboardingScreen: View {
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.openURL) private var openURL
  @Environment(\.verticalSizeClass) private var verticalSizeClass
  @State private var settingsUnavailable = false

  let reason: PrepareHealthRead.Reason
  let isChecking: Bool
  let proceed: () -> Void

  var body: some View {
    let inset = typeSize.isAccessibilitySize ? AppPadding.xregular : AppPadding.xxxlarge
    VStack(spacing: 0) {
      GeometryReader { viewport in
        ScrollView {
          VStack(alignment: .leading, spacing: AppSpacing.xxxlarge) {
            HealthOnboardingArtwork()
              .frame(maxWidth: compactArtwork ? 180 : 380)
              .frame(maxWidth: .infinity)

            VStack(alignment: .leading, spacing: AppSpacing.small) {
              Text(title)
                .font(.title2.bold())
                .foregroundStyle(AppColors.primaryText)
                .accessibilityAddTraits(.isHeader)

              Text(message)
              if reason == .needsAuthorization {
                Text(.onboardingReadAccess)
                  .padding(.top, AppPadding.medium)
              }
            }
            .font(.title3)
            .foregroundStyle(AppColors.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
          }
          .padding(.vertical, AppPadding.xxxlarge)
          .padding(.horizontal, inset)
          .frame(maxWidth: 560, minHeight: viewport.size.height)
          .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .id(reason)
      }

      Button(action: performAction) {
        HStack {
          if isChecking {
            ProgressView()
              .controlSize(.small)
              .accessibilityHidden(true)
          }
          Text(isChecking ? .onboardingChecking : actionTitle)
            .font(.headline)
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
      }
      .buttonStyle(.glassProminent)
      .buttonBorderShape(.capsule)
      .controlSize(.extraLarge)
      .disabled(isChecking)
      .accessibilityIdentifier("button_onboarding_continue")
      .alert(Text(.onboardingSettingsUnavailable), isPresented: $settingsUnavailable) {
        Button(.onboardingRetry, action: performAction)
        Button(role: .cancel) {}
      } message: {
        Text(.onboardingNoData)
      }
      .padding(.horizontal, inset)
      .padding(.vertical, AppPadding.regular)
      .frame(maxWidth: 560)
    }
    .background(AppColors.background)
    .clipShape(.rect(topLeadingRadius: 40, topTrailingRadius: 40))
    .background(AppColors.background.ignoresSafeArea(edges: .bottom).padding(.top, AppPadding.huge))
    .background {
      LinearGradient(
        colors: [.orange.mix(with: AppColors.background, by: 0.55), .pink.mix(with: AppColors.background, by: 0.55)],
        startPoint: .leading,
        endPoint: .trailing
      )
      .ignoresSafeArea()
    }
  }

  private var compactArtwork: Bool {
    typeSize.isAccessibilitySize || verticalSizeClass == .compact
  }

  private var title: LocalizedStringResource {
    switch reason {
    case .needsAuthorization: .onboardingWelcome
    case .noVisibleData: .onboardingNoDataTitle
    case .restricted, .unavailable, .failed: .onboardingHealthAccess
    }
  }

  private var message: LocalizedStringResource {
    switch reason {
    case .needsAuthorization: .onboardingIntroduction
    case .noVisibleData: .onboardingNoData
    case .restricted: .onboardingRestricted
    case .unavailable: .onboardingUnavailable
    case .failed: .onboardingFailed
    }
  }

  private var actionTitle: LocalizedStringResource {
    switch reason {
    case .needsAuthorization: .onboardingContinue
    case .noVisibleData: .onboardingOpenSettings
    case .restricted, .unavailable, .failed: .onboardingRetry
    }
  }

  private func performAction() {
    guard reason == .noVisibleData else {
      proceed()
      return
    }
    // iOS exposes the app's settings URL, but no public URL for its Health permissions.
    guard let url = URL(string: UIApplication.openSettingsURLString) else {
      settingsUnavailable = true
      return
    }
    openURL(url) { accepted in
      settingsUnavailable = !accepted
    }
  }
}
