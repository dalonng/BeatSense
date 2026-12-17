#if AABDEVELOP
  @testable import AACUseCases
  import AANModels
  import Foundation
  import Testing

  struct TodayLoadTraceTests {
    @Test func `overlapping refreshes keep parallel card timings separate`() async throws {
      let first = TodayLoadTrace()
      let second = TodayLoadTrace()
      async let initial: Void = recordCards(in: first, duration: .milliseconds(1))
      async let revalidation: Void = recordCards(in: second, duration: .milliseconds(2))
      _ = await (initial, revalidation)

      #expect(TodayLoadTrace.current == nil)
      for (index, trace) in [first, second].enumerated() {
        let sections = trace.sections
        #expect(sections.map(\.name) == TodayHealthMetric.allCases.map(\.rawValue))
        for section in sections {
          let read = try #require(section.timings.first)
          #expect(read.elapsed == .milliseconds(index + 1))
        }
      }
    }

    @Test(arguments: [TodayHealthMetric.restingHeartRate, .heartRateVariability])
    func `trend and card baseline calculations are timed separately`(metric: TodayHealthMetric) throws {
      let history = try #require(ReadDailyHealthTrend(now: .now, calendar: .current))
      let trace = TodayLoadTrace()
      TodayLoadTrace.$current.withValue(trace) {
        _ = history(metric, from: [])
        _ = history.readToday(metric, from: [])
      }
      let section = try #require(trace.sections.first)
      #expect(section.name == metric.rawValue)
      #expect(section.timings.map(\.name) == [
        "ReadDailyHealthTrend", "ReadTodayHealth (trend)",
        "CalculateTodayPersonalBaseline (trend)", "CalculateTodayPersonalBaseline",
      ])
    }

    @Test func `snapshot misses and skipped reads remain distinct from zero duration reads`() throws {
      let trace = TodayLoadTrace()
      trace.record(.snapshot, .snapshotRead, .zero, status: "miss")
      trace.record(.measurement(.heartRate), .sync, .milliseconds(2), status: "reused")
      let finished = trace.sections
      trace.record(.measurement(.heartRate), .read, .milliseconds(5))

      let snapshot = try #require(finished.first)
      #expect(snapshot.status == "miss")
      #expect(snapshot.timings.first?.elapsed == .zero)
      let card = try #require(finished.last)
      #expect(card.status == "reused")
      #expect(card.timings.map(\.name) == ["SynchronizeMeasurementHistory"])
    }

    private func recordCards(in trace: TodayLoadTrace, duration: Duration) async {
      await TodayLoadTrace.$current.withValue(trace) {
        await withTaskGroup(of: Void.self) { tasks in
          for metric in TodayHealthMetric.allCases {
            tasks.addTask {
              TodayLoadTrace.current?.record(.measurement(metric), .read, duration)
            }
          }
        }
      }
    }
  }
#endif
