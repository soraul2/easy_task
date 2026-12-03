import Testing
@testable import EasyTaskCore

@Test
func taskEstimateRulesKeepExistingNonnegativeValuesAndRejectMalformedInputs() throws {
    #expect(try TaskEstimateRules.parse("") == nil)
    #expect(try TaskEstimateRules.parse(" \n ") == nil)
    for minutes in [0, 1, 1440, 1441, Int.max] {
        #expect(TaskEstimateRules.isValid(minutes))
        #expect(try TaskEstimateRules.parse(" \(minutes) ") == minutes)
    }
    #expect(TaskEstimateRules.isValid(nil))
    #expect(!TaskEstimateRules.isValid(-1))
    for input in ["-1", "1.5", "분", String(Int.max) + "0"] {
        #expect(throws: TaskEstimateRules.Failure.invalidMinutes) { try TaskEstimateRules.parse(input) }
    }
}

@Test
func taskEstimateTotalsAndFocusSuggestionsHandleLargeExistingValuesWithoutChangingThem() {
    #expect(TaskEstimateRules.totalMinutes([]) == 0)
    #expect(TaskEstimateRules.totalMinutes([0, 1441, 25]) == 1466)
    #expect(TaskEstimateRules.totalMinutes([Int.max, 0]) == Int.max)
    #expect(TaskEstimateRules.totalMinutes([Int.max, 1]) == nil)
    #expect(TaskEstimateRules.totalMinutes([Int.max, Int.max]) == nil)
    #expect(FocusTimerRules.suggestedFocusMinutes(estimatedMinutes: Int.max) == 120)
    #expect(!EstimatedTimeFormatter.short(Int.max).isEmpty)
}
