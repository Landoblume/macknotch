import AppKit
import SwiftUI

/// A borderless window that floats over the menu bar. It takes the keyboard only when a text
/// field in it is clicked, and never makes Perch the active app.
final class NotchPanel: NSPanel {
    init() {
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = true
        // Perch is never the active app, and macOS hides the tooltips of inactive ones.
        allowsToolTipsWhenApplicationIsInactive = true
    }

    var onCancel: () -> Void = {}

    /// Keys pressed before the command bar is ready, or nil when nothing waits for it.
    private var heldKeys: [NSEvent]?
    private var focusTask: Task<Void, Never>?

    /// Takes the keyboard, puts the cursor in the command bar as soon as that is on screen, and
    /// keeps what is typed until then. SwiftUI's own focus is ignored on some openings.
    func startTyping() {
        heldKeys = []
        makeKey()
        focusTask?.cancel()
        focusTask = Task { [weak self] in
            for _ in 0..<100 {
                guard let self, !Task.isCancelled else { return }
                if let contentView, let field = Self.topField(in: contentView), makeFirstResponder(field) { return }
                try? await Task.sleep(for: .milliseconds(10))
            }
            self?.heldKeys = nil
        }
    }

    func stopTyping() {
        focusTask?.cancel()
        heldKeys = nil
    }

    /// The command bar is above any text field of a module.
    private static func topField(in view: NSView) -> NSTextField? {
        func fields(in view: NSView) -> [NSTextField] {
            if let field = view as? NSTextField, field.isEditable { return [field] }
            return view.subviews.flatMap(fields)
        }
        return fields(in: view).max { $0.convert($0.bounds, to: nil).maxY < $1.convert($1.bounds, to: nil).maxY }
    }

    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let isDone = super.makeFirstResponder(responder)
        if heldKeys != nil, firstResponder is NSTextView {
            // Afterwards, because the field selects its text once it has the keyboard.
            DispatchQueue.main.async { [weak self] in
                guard let self, let keys = heldKeys else { return }
                heldKeys = nil
                keys.forEach { self.sendEvent($0) }
            }
        }
        return isDone
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Clicking text in a window without the keyboard only hands it the keyboard, and the click
    /// is lost. Taking the keyboard first lets that same click place the cursor.
    override func sendEvent(_ event: NSEvent) {
        // Escape, which is 53, still closes the notch.
        if heldKeys != nil, event.type == .keyDown, event.keyCode != 53 {
            heldKeys?.append(event)
            return
        }
        if event.type == .leftMouseDown, !isKeyWindow, let contentView,
           Self.hasTextInput(at: event.locationInWindow, in: contentView) {
            makeKey()
        }
        super.sendEvent(event)
    }

    private static func hasTextInput(at point: NSPoint, in view: NSView) -> Bool {
        guard !view.isHidden, view.bounds.contains(view.convert(point, from: nil)) else { return false }
        if let text = view as? NSTextView, text.isEditable || text.isSelectable { return true }
        if let field = view as? NSTextField, field.isEditable { return true }
        return view.subviews.contains { hasTextInput(at: point, in: $0) }
    }

    /// The Escape key.
    override func cancelOperation(_ sender: Any?) { onCancel() }

    /// AppKit would otherwise push the window down below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// The panel is rarely the key window, so without this every first click would be swallowed.
final class NotchHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Reports the pointer arriving and files being dragged in.
final class NotchContainerView: NSView {
    var onPointerEntered: () -> Void = {}
    /// Also called as the files move.
    var onFilesOver: () -> Void = {}
    var onFilesExited: () -> Void = {}
    var onFilesEnded: () -> Void = {}
    var onFilesDropped: ([URL]) -> Void = { _ in }

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self
        ))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func mouseEntered(with event: NSEvent) { onPointerEntered() }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        // A drag with a source inside this app is a file on its way out of the shelf.
        guard sender.draggingSource == nil, !files(in: sender).isEmpty else { return [] }
        onFilesOver()
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard sender.draggingSource == nil else { return [] }
        onFilesOver()
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        if sender?.draggingSource == nil { onFilesExited() }
    }

    override func draggingEnded(_ sender: NSDraggingInfo) { onFilesEnded() }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = files(in: sender)
        guard sender.draggingSource == nil, !urls.isEmpty else { return false }
        onFilesDropped(urls)
        return true
    }

    private func files(in sender: NSDraggingInfo) -> [URL] {
        sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] ?? []
    }
}
