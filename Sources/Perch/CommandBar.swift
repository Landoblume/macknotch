import AppKit
import PerchCore
import SwiftUI

/// The text field that takes the place of the title when the shortcut opens the notch.
struct CommandField: View {
    let model: AppModel
    @Bindable var state: NotchState
    @FocusState private var isFocused: Bool
    @Environment(\.accent) private var accent

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(accent ?? .white.opacity(0.7))
            TextField("Type a command…", text: $state.query)
                .textFieldStyle(.plain)
                .foregroundStyle(.white)
                .focused($isFocused)
                .onSubmit { state.run(model) }
                .onKeyPress(.downArrow) { move(1) }
                .onKeyPress(.upArrow) { move(-1) }
        }
        .onAppear { isFocused = true }
        .onChange(of: state.query) { state.selection = 0 }
    }

    private func move(_ step: Int) -> KeyPress.Result {
        let count = model.commands(for: state.query).count
        // While typing Japanese and the like, the arrows choose among the suggested words.
        let isComposing = NSApp.windows.contains { ($0.firstResponder as? NSTextView)?.hasMarkedText() == true }
        guard count > 0, !isComposing else { return .ignored }
        state.selection = (state.selection + step + count) % count
        return .handled
    }
}

/// What the typed text could do. The Return key runs the highlighted one.
struct CommandList: View {
    let model: AppModel
    let state: NotchState
    @Environment(\.accent) private var accent

    var body: some View {
        let commands = model.commands(for: state.query)
        VStack(spacing: 2) {
            ForEach(Array(commands.enumerated()), id: \.offset) { index, command in
                let isSelected = index == state.selection
                Button {
                    state.selection = index
                    state.run(model)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: command.symbolName).frame(width: 20)
                        Text(verbatim: command.title).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        if isSelected { Image(systemName: "return").font(.caption).foregroundStyle(.secondary) }
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(
                        (accent ?? .white).opacity(isSelected ? 0.25 : 0), in: RoundedRectangle(cornerRadius: 8)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(isSelected ? 1 : 0.75))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
    }
}

extension NotchState {
    /// Runs the highlighted command, and closes the notch unless there is something to see.
    func run(_ model: AppModel) {
        let commands = model.commands(for: query)
        guard commands.indices.contains(selection) else { return }
        let command = commands[selection]
        query = ""
        if !model.showsResult(of: command) { close() }
        model.run(command)
    }
}

extension AppModel {
    /// Finds the running sessions, which otherwise load only with their module.
    func prepareCommands() {
        if modules.enabled.contains(.agents) { Task { await agents.refresh() } }
    }

    func commands(for query: String) -> [Command] {
        Command.matching(
            query, modules: modules.visible,
            sessions: modules.enabled.contains(.agents) ? agents.sessions.filter { $0.process != nil } : [],
            canAddTasks: tasks.access == .granted
        )
    }

    /// Whether the notch should stay open for it.
    func showsResult(of command: Command) -> Bool {
        switch command {
        case .open, .ask: true
        case .session, .action, .focus, .addTask, .addNote: false
        }
    }

    func run(_ command: Command) {
        switch command {
        case .open(let module): modules.select(module)
        case .session(let session):
            if session.process.map(SessionJump.open) != true {
                NSWorkspace.shared.open(URL(fileURLWithPath: session.folder))
            }
        case .action(.keepAwake): toggles.toggleKeepAwake()
        case .action(.darkMode): toggles.toggleDarkMode()
        case .action(.sleepDisplay): toggles.sleepDisplay()
        case .action(.eyeBreak): EyeBreak.show()
        case .action(.settings): openSettings()
        case .focus(let minutes): timer.timer.startWork(minutes: minutes, at: Date())
        case .addTask(let text):
            let isAdded = tasks.add(text)
            showNotice(
                symbol: isAdded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                text: NotchModule.tasks.title, seconds: 3
            )
        case .addNote(let text):
            notes.add()
            notes.selectedText = text
            showNotice(symbol: "checkmark.circle.fill", text: NotchModule.notes.title, seconds: 3)
        case .ask(let text):
            modules.select(.assistant)
            assistant.mode = .ask
            assistant.prompt = text
            Task {
                // If there is nothing to ask yet, the text waits in the field.
                if !assistant.isAvailable { await assistant.load() }
                if assistant.isAvailable { await assistant.send() }
            }
        }
    }
}
