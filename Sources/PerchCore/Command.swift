import Foundation

/// Something that can be done from the command bar.
public enum Command: Equatable, Sendable {
    public enum Action: String, CaseIterable, Sendable {
        case keepAwake, darkMode, sleepDisplay, eyeBreak, settings

        public var title: String { localized(englishTitle) }

        private var englishTitle: String {
            switch self {
            case .keepAwake: "Keep Mac awake"
            case .darkMode: "Dark mode"
            case .sleepDisplay: "Turn off display"
            case .eyeBreak: "Eye break"
            case .settings: "Settings"
            }
        }
    }

    case open(NotchModule)
    case session(AgentSession)
    case action(Action)
    case focus(minutes: Int)
    case addTask(String)
    case addNote(String)
    case ask(String)

    public var title: String {
        switch self {
        case .open(let module): module.title
        case .session(let session): session.title ?? session.project
        case .action(let action): action.title
        case .focus(let minutes): localized("Focus for %@ minutes", "\(minutes)")
        case .addTask(let text): localized("Add “%@” to Tasks", text)
        case .addNote(let text): localized("Save “%@” as a note", text)
        case .ask(let text): localized("Ask the assistant “%@”", text)
        }
    }

    public var symbolName: String {
        switch self {
        case .open(let module): module.symbolName
        case .session: "terminal"
        case .action(.keepAwake): "cup.and.saucer.fill"
        case .action(.darkMode): "circle.lefthalf.filled"
        case .action(.sleepDisplay): "display"
        case .action(.eyeBreak): "eye"
        case .action(.settings): "gearshape"
        case .focus: "timer"
        case .addTask: "checklist"
        case .addNote: "note.text"
        case .ask: "sparkles"
        }
    }

    public static let limit = 6

    /// What the user may mean, the best guess first.
    /// - Parameters:
    ///   - modules: The ones that are on. Commands of the others are left out.
    ///   - sessions: Claude Code sessions that are running.
    public static func matching(
        _ query: String, modules: [NotchModule], sessions: [AgentSession] = [], canAddTasks: Bool = true
    ) -> [Command] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }

        /// Anything can be a task, a note, or a question.
        var writing: [Command] = []
        if canAddTasks, modules.contains(.tasks) { writing.append(.addTask(text)) }
        if modules.contains(.notes) { writing.append(.addNote(text)) }
        if modules.contains(.assistant) {
            let isQuestion = text.hasSuffix("?") || text.hasSuffix("？")
            writing.insert(.ask(text), at: isQuestion ? 0 : writing.count)
        }

        if let command = named(text, among: writing) { return [command] }

        var found: [Command] = []
        if modules.contains(.timer), let minutes = minutes(in: text) { found.append(.focus(minutes: minutes)) }
        let named = sessions.map(Command.session) + modules.map(Command.open) + Action.allCases.map(Command.action)
        let ranked = named.enumerated()
            .compactMap { index, command in rank(of: text, in: command.title).map { ($0, index, command) } }
            .sorted { ($0.0, $0.1) < ($1.0, $1.1) }
        found += ranked.map(\.2)
        return found.prefix(limit - writing.count) + writing
    }

    /// Reads "task buy milk", "note …" and "ask …".
    private static func named(_ text: String, among writing: [Command]) -> Command? {
        let parts = text.split(maxSplits: 1, whereSeparator: \.isWhitespace)
        guard parts.count == 2 else { return nil }
        let word = fold(String(parts[0]))
        let rest = String(parts[1])
        for command in writing {
            switch command {
            case .addTask where ["task", "todo", fold(NotchModule.tasks.title)].contains(word): return .addTask(rest)
            case .addNote where ["note", fold(NotchModule.notes.title)].contains(word): return .addNote(rest)
            case .ask where ["ask", fold(localized("Ask"))].contains(word): return .ask(rest)
            default: continue
            }
        }
        return nil
    }

    /// Reads "25", "25m", "focus 25" and "timer 25 min".
    static func minutes(in text: String) -> Int? {
        let words = fold(text).split { !$0.isNumber && !$0.isLetter }
            .flatMap { word -> [Substring] in
                let digits = word.prefix(while: \.isNumber)
                return [digits, word.dropFirst(digits.count)].filter { !$0.isEmpty }
            }
        let numbers = words.compactMap { Int($0) }
        guard numbers.count == 1, (1...90).contains(numbers[0]) else { return nil }
        let known = ["m", "min", "mins", "minute", "minutes", "timer", "focus"]
            + fold(NotchModule.timer.title).split(separator: " ").map(String.init)
        return words.allSatisfy { Int($0) != nil || known.contains(String($0)) } ? numbers[0] : nil
    }

    /// Lower is better: the start of the title, then of a later word, then anywhere inside.
    static func rank(of query: String, in title: String) -> Int? {
        let query = fold(query)
        let title = fold(title)
        if title.hasPrefix(query) { return 0 }
        if title.contains(" " + query) { return 1 }
        return query.count > 1 && title.contains(query) ? 2 : nil
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }
}
