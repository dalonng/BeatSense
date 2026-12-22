import AANModels
import SwiftUI

public struct TodayMetricValue: View {
  public enum Style {
    case uniform
    case prominent
    case statistic
  }

  @Environment(\.locale) private var locale

  private let metric: TodayHealthMetric
  private let value: Double
  private let style: Style

  public init(metric: TodayHealthMetric, value: Double, style: Style = .uniform) {
    self.metric = metric
    self.value = value
    self.style = style
  }

  public var body: some View {
    let fonts = fonts
    let label = if let unitFont = fonts.unit {
      labelWithSmallUnit(unitFont)
    } else {
      Self.label(metric: metric, value: value, locale: locale)
    }
    label
      .font(fonts.number.weight(.semibold).monospacedDigit())
      .accessibilityLabel(Self.label(metric: metric, value: value, locale: locale, spoken: true))
  }

  public static func label(metric: TodayHealthMetric, value: Double, locale: Locale, spoken: Bool = false) -> Text {
    if let resource = labelResource(metric: metric, value: value, locale: locale, spoken: spoken) {
      return Text(resource)
    }
    return Text(verbatim: value.formatted(percentStyle(locale: locale)))
  }

  private var fonts: (number: Font, unit: Font?) {
    switch style {
    case .uniform: (.title2, nil)
    case .prominent: (.title, .subheadline)
    case .statistic: (.subheadline, .caption)
    }
  }

  private func labelWithSmallUnit(_ unitFont: Font) -> Text {
    if var formatted = Self.localizedMeasurement(metric: metric, value: value, locale: locale) {
      for (index, range) in formatted.runs[\.replacementIndex] where index == nil {
        formatted[range].swiftUI.font = unitFont
      }
      return Text(formatted)
    }

    var formatted = value.formatted(Self.percentStyle(locale: locale).attributed)
    for (symbol, range) in formatted.runs[\.numberSymbol] where symbol == .percent {
      formatted[range].swiftUI.font = unitFont
    }
    return Text(formatted)
  }

  static func numberAndUnit(
    metric: TodayHealthMetric,
    value: Double,
    locale: Locale
  ) -> (number: String, unit: String)? {
    guard let label = localizedMeasurement(metric: metric, value: value, locale: locale) else {
      return nil
    }
    // The replacement contains the entire localized number, including decimal and grouping separators.
    var number = ""
    var unit = ""
    for (index, range) in label.runs[\.replacementIndex] {
      if index == nil {
        unit.append(contentsOf: label[range].characters)
      } else {
        number.append(contentsOf: label[range].characters)
      }
    }
    let symbol = unit.trimmingCharacters(in: .whitespaces)
    guard !number.isEmpty, !symbol.isEmpty else {
      return nil
    }
    return (number, symbol)
  }

  private static func localizedMeasurement(
    metric: TodayHealthMetric,
    value: Double,
    locale: Locale
  ) -> AttributedString? {
    guard var resource = labelResource(metric: metric, value: value, locale: locale, spoken: false) else {
      return nil
    }
    resource.locale = locale
    var options = AttributedString.LocalizationOptions()
    options.applyReplacementIndexAttribute = true
    return AttributedString(localized: resource, options: options)
  }

  private static func percentStyle(locale: Locale) -> FloatingPointFormatStyle<Double>.Percent {
    .init(locale: locale).precision(.fractionLength(0 ... 1))
  }

  private static func labelResource(
    metric: TodayHealthMetric,
    value: Double,
    locale: Locale,
    spoken: Bool
  ) -> LocalizedStringResource? {
    let digits = metric == .respiratoryRate || metric == .vo2Max ? 1 ... 1 : 0 ... 1
    let number = value.formatted(.number.precision(.fractionLength(digits)).locale(locale))
    switch metric {
    case .heartRate, .restingHeartRate:
      return spoken ? .todayHeartRateSpokenValue(number) : .todayHeartRateValue(number)
    case .respiratoryRate:
      return spoken ? .todayHealthRespiratoryRateSpokenValue(number) : .todayHealthRespiratoryRateValue(number)
    case .heartRateVariability:
      return spoken ? .todayHealthHeartRateVariabilitySpokenValue(number) :
        .todayHealthHeartRateVariabilityValue(number)
    case .vo2Max:
      return spoken ? .todayHealthFitnessSpokenValue(number) : .todayHealthFitnessValue(number)
    case .bloodOxygen:
      return nil
    }
  }
}
