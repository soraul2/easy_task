import Foundation
import Testing
@testable import EasyTaskCore

@Test
func integrityDayKeyLookupPreservesCanonicalDatesAndRejectsInvalidKeys() throws {
    for zone in ["Asia/Seoul", "America/Los_Angeles", "America/Sao_Paulo", "Pacific/Apia"] {
        var calendar = DayKey.calendar
        calendar.timeZone = try #require(TimeZone(identifier: zone))
        let lookup = IntegrityDayKeyLookup(calendar: calendar)
        for key in ["2024-02-29", "2026-03-08", "2026-11-01", "2018-11-04", "2011-12-30",
                    "0000-01-01", "0001-01-01", "9999-12-31", "2025-12-31", "2026-01-01",
                    "2023-02-29", "2026-13-01", "2026-01-32", "2026-1-01",
                    " 2026-01-01", "2026-01-01 ", "", "not-a-day"] {
            let expected = DayKey.date(from: key, calendar: calendar)
            for _ in 0..<3 {
                #expect(lookup.date(from: key) == expected)
                #expect(lookup.validKey(key) == (expected == nil ? nil : key))
            }
            if let expected {
                #expect(lookup.key(for: expected) == key)
                #expect(lookup.startOfDay(for: expected.addingTimeInterval(3_600)) == expected)
            }
        }
        #expect(lookup.validKey("2023-02-29") == nil)
        #expect(lookup.validKey("2024-02-29") == "2024-02-29")
    }
}

@Test
func integrityDayKeyLookupDoesNotReuseDatesAcrossTimeZonesOrPasses() throws {
    var calendar = DayKey.calendar
    calendar.timeZone = try #require(TimeZone(identifier: "Asia/Seoul"))
    let firstPass = IntegrityDayKeyLookup(calendar: calendar)
    let key = "2026-03-08"
    let seoul = try #require(firstPass.date(from: key))

    calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
    let nextPass = IntegrityDayKeyLookup(calendar: calendar)
    let losAngeles = try #require(nextPass.date(from: key))
    #expect(seoul != losAngeles)
    #expect(firstPass.date(from: key) == seoul)
    #expect(nextPass.date(from: key) == losAngeles)
    #expect(nextPass.key(for: losAngeles) == key)
}

@Test
func integrityDayKeyLookupStillValidatesKeysBeyondItsCacheCapacity() throws {
    var calendar = DayKey.calendar
    calendar.timeZone = try #require(TimeZone(identifier: "Asia/Seoul"))
    let lookup = IntegrityDayKeyLookup(calendar: calendar)
    let first = try #require(DayKey.date(from: "2024-01-01", calendar: calendar))
    for offset in 0..<600 {
        let day = try #require(calendar.date(byAdding: .day, value: offset, to: first))
        let key = DayKey.key(for: day, calendar: calendar)
        #expect(lookup.date(from: key) == day)
    }
    #expect(lookup.date(from: "2026-02-30") == nil)
    #expect(lookup.validKey("2026-02-28") == "2026-02-28")
    #expect(lookup.date(from: "2024-01-01") == first)
}
