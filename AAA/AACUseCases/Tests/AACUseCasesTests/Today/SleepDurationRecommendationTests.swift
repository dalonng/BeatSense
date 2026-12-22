import AACUseCases
import AANModels
import Foundation
import Testing

struct SleepDurationRecommendationTests {
  @Test(arguments: [
    (0 ... 3, 14 ... 17),
    (4 ... 11, 12 ... 15),
    (12 ... 35, 11 ... 14),
    (36 ... 71, 10 ... 13),
    (72 ... 167, 9 ... 11),
    (168 ... 215, 8 ... 10),
    (216 ... 311, 7 ... 9),
    (312 ... 779, 7 ... 9),
    (780 ... 1200, 7 ... 8),
  ])
  func `both ends of each age bracket match the published daily hours`(
    months: ClosedRange<Int>, hours: ClosedRange<Int>
  ) async throws {
    let table = try #require(await ResolveHealthReference()().sleep)
    let first = try #require(table.matching(ageInMonths: months.lowerBound))
    let last = try #require(table.matching(ageInMonths: months.upperBound))
    #expect(first == last)
    #expect(first.hours == hours)
    checkDurationBoundaries(for: first)
  }

  @Test func `adult defaults do not claim to know an age group`() async throws {
    let table = try #require(await ResolveHealthReference()().sleep)
    typealias Result = ReadSleepRecommendation.Result
    for result in [Result.needsAuthorization, .ageUnavailable, .failed] {
      #expect(result.recommendation(in: table) == table.adult)
      #expect(result.usesAdultDefault)
    }
    let adult = try #require(table.matching(ageInMonths: 26 * 12))
    #expect(adult == table.adult)
    #expect(adult.age == .years(26 ... 64))
    #expect(!Result.matched(adult).usesAdultDefault)
    #expect(table.matching(ageInMonths: -1) == nil)
    #expect(table.all.count == 9)
    #expect(table.matching(ageInMonths: 25 * 12) != adult)
    #expect(table.matching(ageInMonths: Int.max)?.age == .yearsAndOlder(65))
    #expect(table.source.url.host() == "www.thensf.org")
  }

  private func checkDurationBoundaries(for range: SleepDurationRecommendation) {
    let lower = Double(range.hours.lowerBound * 3600)
    let upper = Double(range.hours.upperBound * 3600)
    func position(_ seconds: TimeInterval) -> SleepDurationRecommendation.Position {
      let end = Date(timeIntervalSinceReferenceDate: 0)
      let summary = SleepSummary(
        startDate: end.addingTimeInterval(-seconds - 600), endDate: end,
        stageDurations: [.awake: 600, .deep: 300, .asleep: seconds - 300]
      )
      return range.position(for: summary)
    }
    #expect(position(lower - 1) == .below)
    #expect(position(lower) == .within)
    #expect(position(upper) == .within)
    #expect(position(upper + 1) == .above)
  }
}
