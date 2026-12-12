import Foundation

/// The library's groups, newest first (`S-7-long-library`): Today, Yesterday, the other days of this week by name, the rest of
/// this month, the months of this year, then months with their year.
public enum LibraryGroups {
    public struct Group<Item> {
        public let title: String
        /// A day's group: its rows show their time, the others their day.
        public let byDay: Bool
        public var items: [Item]

        public init(title: String, byDay: Bool, items: [Item]) {
            self.title = title
            self.byDay = byDay
            self.items = items
        }
    }

    /// `byDay`: every day a group of its own, as search results are (`S-7-search`).
    public static func group<Item>(_ items: [Item], date: (Item) -> Date, now: Date, calendar: Calendar, byDay: Bool = false) -> [Group<Item>] {
        var groups: [Group<Item>] = []
        // A name is found once a day: naming every one of a thousand items takes most of a frame.
        var named: (day: Date, title: String, byDay: Bool)?
        for item in items.sorted(by: { date($0) > date($1) }) {
            let start = calendar.startOfDay(for: date(item))
            if named?.day != start {
                let (title, day) = name(of: date(item), now: now, calendar: calendar, byDay: byDay)
                named = (start, title, day)
            }
            let (title, day) = (named!.title, named!.byDay)
            if groups.last?.title == title { groups[groups.count - 1].items.append(item) } else {
                groups.append(Group(title: title, byDay: day, items: [item]))
            }
        }
        return groups
    }

    /// A row's day outside a day's group: "20 Nov".
    public static func day(_ date: Date, calendar: Calendar) -> String {
        date.formatted(style("\(day: .defaultDigits) \(month: .abbreviated)", calendar))
    }

    /// A row's title: the given one, or the time for a recording nobody named yet. "iPhone …" files came from the iPhone app,
    /// gone since S46; they stay in the owner's library.
    public static func title(id: String, title: String, time: String) -> String {
        if !title.isEmpty, title != id { return title }
        if id.hasPrefix("Recording ") { return "Recording at \(time)" }
        if id.hasPrefix("iPhone ") { return "iPhone recording at \(time)" }
        return id
    }

    private static func name(of date: Date, now: Date, calendar: Calendar, byDay: Bool) -> (String, Bool) {
        // shortcut: a date after today (a wrong clock) counts as today; nothing better to say about it.
        if calendar.startOfDay(for: date) >= calendar.startOfDay(for: now) { return ("Today", true) }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) { return ("Yesterday", true) }
        if byDay, !calendar.isDate(date, equalTo: now, toGranularity: .year) {
            return (date.formatted(style("\(weekday: .wide) \(day: .defaultDigits) \(month: .wide) \(year: .defaultDigits)", calendar)), true)
        }
        if byDay || calendar.dateInterval(of: .weekOfYear, for: now)?.contains(date) == true {
            return (date.formatted(style("\(weekday: .wide) \(day: .defaultDigits) \(month: .wide)", calendar)), true)
        }
        let month = date.formatted(style("\(month: .wide)", calendar))
        if calendar.isDate(date, equalTo: now, toGranularity: .month) { return ("Earlier in " + month, false) }
        if calendar.isDate(date, equalTo: now, toGranularity: .year) { return (month, false) }
        return (date.formatted(style("\(month: .wide) \(year: .defaultDigits)", calendar)), false)
    }

    /// English names in the calendar's time zone, as the rest of the app's words.
    private static func style(_ format: Date.FormatString, _ calendar: Calendar) -> Date.VerbatimFormatStyle {
        Date.VerbatimFormatStyle(format: format, locale: Locale(identifier: "en_US_POSIX"), timeZone: calendar.timeZone, calendar: calendar)
    }
}
