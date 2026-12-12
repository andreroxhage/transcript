/// Try a Sample's made-up meeting (S47-D6), spoken on the user's own Mac by two of its voices: Apple's voices may not be
/// redistributed, so no recording ships with the app. Swedish on a Mac set to Swedish, English on every other.
public enum SampleMeeting {
    public struct Line: Sendable, Equatable {
        /// 0 or 1: which of the two voices.
        public let speaker: Int
        public let text: String
    }

    public struct Script: Sendable, Equatable {
        public let language: String
        public let lines: [Line]
    }

    public static func script(language: String) -> Script { language == "sv" ? swedish : english }

    static let swedish = Script(language: "sv", lines: [
        Line(speaker: 0, text: "Hej och välkommen till veckomötet. I dag pratar vi om budgeten och lanseringen."),
        Line(speaker: 1, text: "Tack. Budgeten är nästan klar, men vi väntar på siffrorna från marknadsavdelningen."),
        Line(speaker: 0, text: "När kan du skicka den till styrelsen?"),
        Line(speaker: 1, text: "På fredag, om siffrorna kommer i morgon. Leverantören är också sen, så vi kan behöva flytta lanseringen."),
        Line(speaker: 0, text: "Det låter rimligt. Jag ringer leverantören i eftermiddag och uppdaterar planen före måndag."),
    ])

    static let english = Script(language: "en", lines: [
        Line(speaker: 0, text: "Good morning, and welcome to the weekly meeting. Today we talk about the budget and the launch."),
        Line(speaker: 1, text: "Thanks. The budget is almost ready, but we are still waiting for the numbers from marketing."),
        Line(speaker: 0, text: "When can you send it to the board?"),
        Line(speaker: 1, text: "On Friday, if the numbers arrive tomorrow. The supplier is late too, so we may have to move the launch."),
        Line(speaker: 0, text: "That sounds fair. I will call the supplier this afternoon and update the plan before Monday."),
    ])
}
