import AANModels

enum TodayDestination: Hashable {
  case sleep
  case metric(TodayHealthMetric)
}
