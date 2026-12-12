import Foundation
import Testing
@testable import TranscribeKit

@Suite struct LibraryGroupsTests {
    /// Stockholm, weeks from Monday, as on the owner's Mac.
    static let stockholm: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        calendar.firstWeekday = 2
        return calendar
    }()

    static func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0, in calendar: Calendar = stockholm) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    static func titles(_ dates: [Date], now: Date, calendar: Calendar = stockholm) -> [String] {
        LibraryGroups.group(dates, date: { $0 }, now: now, calendar: calendar).map(\.title)
    }

    /// `S-7-long-library` on Thursday 26 November 2026: one recording a group, its names top to bottom.
    @Test func theBoardsGroups() {
        let now = Self.at(2026, 11, 26, 10, 30)
        let dates = [(2026, 11, 26), (2026, 11, 25), (2026, 11, 23), (2026, 11, 20), (2026, 10, 28), (2026, 9, 6),
                     (2026, 6, 10), (2025, 12, 28), (2025, 11, 8)].map { Self.at($0.0, $0.1, $0.2) }
        #expect(Self.titles(dates, now: now) == ["Today", "Yesterday", "Monday 23 November", "Earlier in November", "October",
                                                  "September", "June", "December 2025", "November 2025"])
    }

    /// Rows in a day's group show their time, the others their day (`20 Nov · 18 min`).
    @Test func dayGroupsAreMarked() {
        let now = Self.at(2026, 11, 26)
        let groups = LibraryGroups.group([Self.at(2026, 11, 26), Self.at(2026, 11, 23), Self.at(2026, 11, 20)], date: { $0 }, now: now, calendar: Self.stockholm)
        #expect(groups.map(\.byDay) == [true, true, false])
        #expect(LibraryGroups.day(Self.at(2026, 11, 20), calendar: Self.stockholm) == "20 Nov")
        #expect(LibraryGroups.day(Self.at(2026, 9, 6), calendar: Self.stockholm) == "6 Sep")
    }

    @Test func newestFirstInAndBetweenGroups() {
        let now = Self.at(2026, 11, 26, 18)
        let dates = [Self.at(2026, 11, 26, 9), Self.at(2026, 10, 2), Self.at(2026, 11, 26, 15), Self.at(2026, 10, 20)]
        let groups = LibraryGroups.group(dates, date: { $0 }, now: now, calendar: Self.stockholm)
        #expect(groups.map(\.title) == ["Today", "October"])
        #expect(groups.map(\.items) == [[dates[2], dates[0]], [dates[3], dates[1]]])
    }

    @Test func anEmptyLibraryHasNoGroups() {
        #expect(LibraryGroups.group([Date](), date: { $0 }, now: Self.at(2026, 11, 26), calendar: Self.stockholm).isEmpty)
    }

    /// A minute before midnight is yesterday's, midnight today's.
    @Test func midnightStartsTheDay() {
        let now = Self.at(2026, 11, 26, 0, 5)
        #expect(Self.titles([Self.at(2026, 11, 26, 0, 0)], now: now) == ["Today"])
        #expect(Self.titles([Self.at(2026, 11, 25, 23, 59)], now: now) == ["Yesterday"])
    }

    /// The same moment is today in Stockholm and yesterday in New York: the calendar's time zone decides.
    @Test func theCalendarsTimeZoneDecides() {
        var newYork = Self.stockholm
        newYork.timeZone = TimeZone(identifier: "America/New_York")!
        let now = Self.at(2026, 11, 26, 9)  // 03:00 in New York
        let recording = Self.at(2026, 11, 26, 2)  // 20:00 the day before in New York
        #expect(Self.titles([recording], now: now) == ["Today"])
        #expect(Self.titles([recording], now: now, calendar: newYork) == ["Yesterday"])
    }

    /// Days of this week stay days over New Year; the old year's months carry their year.
    @Test func theYearChanges() {
        let now = Self.at(2027, 1, 2)  // Saturday; the week began Monday 28 December
        let dates = [Self.at(2027, 1, 1), Self.at(2026, 12, 29), Self.at(2026, 12, 20), Self.at(2026, 3, 4)]
        #expect(Self.titles(dates, now: now) == ["Yesterday", "Tuesday 29 December", "December 2026", "March 2026"])
    }

    /// The week starts where the calendar says: on a Sunday-first calendar last Sunday is this week's.
    @Test func theCalendarsWeekDecides() {
        var sundays = Self.stockholm
        sundays.firstWeekday = 1
        let now = Self.at(2026, 11, 26)
        let sunday = Self.at(2026, 11, 22)
        #expect(Self.titles([sunday], now: now) == ["Earlier in November"])
        #expect(Self.titles([sunday], now: now, calendar: sundays) == ["Sunday 22 November"])
    }

    /// `S-7-search`: found recordings by day, also before this week, with the year before this one.
    @Test func searchResultsByDay() {
        let now = Self.at(2026, 11, 26, 10, 30)
        let dates = [(2026, 11, 25), (2026, 11, 25), (2026, 11, 20), (2026, 3, 2), (2025, 11, 20)].map { Self.at($0.0, $0.1, $0.2) }
        let groups = LibraryGroups.group(dates, date: { $0 }, now: now, calendar: Self.stockholm, byDay: true)
        #expect(groups.map(\.title) == ["Yesterday", "Friday 20 November", "Monday 2 March", "Thursday 20 November 2025"])
        #expect(groups.allSatisfy { $0.byDay })
        #expect(groups.map(\.items.count) == [2, 1, 1, 1])
    }

    /// S46-D3: the iPhone app is gone, its recordings stay. One nobody transcribed reads as a recording by its time, as the Mac's
    /// own do; a transcript keeps the heading it has.
    @Test func leftIPhoneRecordingsReadAsRecordings() {
        #expect(LibraryGroups.title(id: "iPhone 2026-11-25 14.30.00", title: "", time: "14:30") == "iPhone recording at 14:30")
        #expect(LibraryGroups.title(id: "iPhone 2026-11-25 14.30.00", title: "iPhone 2026-11-25 14.30.00", time: "14:30") == "iPhone recording at 14:30")
        #expect(LibraryGroups.title(id: "iPhone 2026-11-25 14.30.00", title: "Veckomöte", time: "14:30") == "Veckomöte")
        #expect(LibraryGroups.title(id: "Recording 2026-11-25 14.30.00", title: "", time: "14:30") == "Recording at 14:30")
        #expect(LibraryGroups.title(id: "Intervju 3", title: "", time: "14:30") == "Intervju 3")
    }
}
