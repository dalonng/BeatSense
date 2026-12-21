import AAGComponents

extension HealthCardMetric {
  /// Both tabs lead with sleep. Trends gives each row of a Today card its own chart.
  static let todayGroups: [[HealthCardMetric]] = [
    [.measurement(.restingHeartRate), .sleepHeartRate, .measurement(.heartRateVariability)],
    [.measurement(.bloodOxygen)],
    [.measurement(.respiratoryRate)],
    [.measurement(.heartRate)],
  ]

  static let trendOrder = todayGroups.flatMap(\.self)
}
