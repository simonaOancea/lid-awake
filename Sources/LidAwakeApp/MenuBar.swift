import AppKit
import LidAwakeCore

/// The status item, its menu and the lid-open panel. Spec 5.1 and 5.2.
final class MenuBar: NSObject, NSMenuDelegate {
    struct Actions {
        /// A choice in the menu changed and should take effect now.
        var changed: () -> Void
        /// The menu was opened.
        var opened: () -> Void
        var sendTestMessage: (@escaping (MessageOutcome) -> Void) -> Void
    }

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let preferences: Preferences
    private let logPaths: [String]
    private let actions: Actions

    private let headline = NSMenuItem(title: "Starting", action: nil, keyEquivalent: "")
    private let on = NSMenuItem(title: "On", action: #selector(chooseOn), keyEquivalent: "")
    private let off = NSMenuItem(title: "Off", action: #selector(chooseOff), keyEquivalent: "")
    private let sounds = NSMenuItem(title: "Sounds", action: #selector(toggleSounds), keyEquivalent: "")
    private let message = NSMenuItem(title: "Message my phone", action: #selector(toggleMessage), keyEquivalent: "")
    private let recipient = NSMenuItem(title: "Message recipient…", action: #selector(askRecipient), keyEquivalent: "")
    private let test = NSMenuItem(title: "Send a test message", action: #selector(sendTest), keyEquivalent: "")
    private let lastRun = NSMenuItem(title: "", action: nil, keyEquivalent: "")

    private var shown: MenuModel?
    private var popover: NSPopover?
    /// The summary on show. It stays until the owner clicks it or opens the menu.
    private var summary: Summary?

    init(preferences: Preferences, logPaths: [String], actions: Actions) {
        self.preferences = preferences
        self.logPaths = logPaths
        self.actions = actions
        super.init()

        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        headline.isEnabled = false
        lastRun.isEnabled = false
        let log = NSMenuItem(title: "Show log", action: #selector(showLog), keyEquivalent: "")
        let quit = NSMenuItem(title: "Quit", action: #selector(quit), keyEquivalent: "q")
        for entry in [headline, .separator(), on, off, .separator(), sounds, message, recipient, test,
                      .separator(), lastRun, log, quit] {
            entry.target = self
            menu.addItem(entry)
        }
        item.menu = menu
        render(.idle)
        refreshChoices()
    }

    /// Called on every tick. Redraws only what changed.
    func update(_ model: MenuModel) {
        if model != shown {
            shown = model
            headline.title = model.headline
            render(model.icon)
        }
        refreshChoices()
        showSummaryIfNeeded()
    }

    /// The lid-open panel: shown under the icon and kept until it is clicked.
    func present(_ summary: Summary) {
        self.summary = summary
        popover?.close()
        popover = nil
        showSummaryIfNeeded()
    }

    // MARK: Drawing

    private func render(_ icon: Icon) {
        guard let button = item.button else { return }
        let symbol: String
        var title = ""
        switch icon {
        case .off, .idle: symbol = "cup.and.saucer"
        case .holding(let count):
            symbol = "cup.and.saucer.fill"
            if count > 0 { title = " \(count)" }
        case .warning: symbol = "exclamationmark.triangle.fill"
        }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "lid-awake")
        image?.isTemplate = true
        button.image = image
        button.title = title
        button.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        button.appearsDisabled = icon == .off
    }

    private func refreshChoices() {
        let hasRecipient = Preferences.isUsable(recipient: preferences.recipient)
        on.state = preferences.modeOn ? .on : .off
        off.state = preferences.modeOn ? .off : .on
        sounds.state = preferences.soundsOn ? .on : .off
        message.state = preferences.messageOn && hasRecipient ? .on : .off
        test.isEnabled = hasRecipient
        if let line = preferences.lastRunLine {
            lastRun.title = "Last lid-shut run: \(line)"
            lastRun.isHidden = false
        } else {
            lastRun.isHidden = true
        }
    }

    /// Called on every tick, so the panel comes back if macOS closed it. Right
    /// after a wake the menu bar is rearranged, which can take the panel with
    /// it; and showing a popover on a view without a window raises an exception.
    private func showSummaryIfNeeded() {
        guard let summary, popover?.isShown != true,
              let button = item.button, button.window?.isVisible == true else { return }

        // One label per line in a stack, with a margin: the panel takes the size of its text.
        let stack = NSStackView(views: summary.lines.map { NSTextField(labelWithString: $0) })
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        let view = ClickView()
        view.onClick = { [weak self] in self?.dismissSummary() }
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -12),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
        ])
        let size = stack.fittingSize
        view.frame = NSRect(x: 0, y: 0, width: size.width + 32, height: size.height + 24)
        let controller = NSViewController()
        controller.view = view

        let popover = NSPopover()
        popover.behavior = .applicationDefined
        popover.contentViewController = controller
        popover.contentSize = view.frame.size
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        self.popover = popover
    }

    private func dismissSummary() {
        summary = nil
        popover?.close()
        popover = nil
    }

    // MARK: The menu

    func menuWillOpen(_ menu: NSMenu) {
        dismissSummary()
        actions.opened()
    }

    @objc private func chooseOn() {
        preferences.modeOn = true
        actions.changed()
    }

    @objc private func chooseOff() {
        preferences.modeOn = false
        actions.changed()
    }

    @objc private func toggleSounds() {
        preferences.soundsOn.toggle()
        actions.changed()
    }

    @objc private func toggleMessage() {
        if !Preferences.isUsable(recipient: preferences.recipient) {
            // Ticking it for the first time is how the recipient gets entered.
            askRecipient()
            return
        }
        preferences.messageOn.toggle()
        actions.changed()
    }

    @objc private func askRecipient() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Where should lid-awake send its messages?"
        alert.informativeText = "Your own phone number or Apple ID email, as you would type it in Messages."
            + " It is kept on this Mac only."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = preferences.recipient
        field.placeholderString = "+40…"
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard Preferences.isUsable(recipient: field.stringValue) else {
            say("That does not look like a phone number or an email address.", "Nothing was changed.")
            return
        }
        preferences.recipient = field.stringValue
        preferences.messageOn = true
        actions.changed()
    }

    @objc private func sendTest() {
        actions.sendTestMessage { [weak self] outcome in
            let detail: String
            switch outcome {
            case .handedOver: return
            case .failed(let why): detail = why
            case .timedOut:
                detail = "Messages did not answer in 20 seconds. If macOS asked for permission to control Messages,"
                    + " allow it and try again."
            }
            // The outcome arrives on the main queue. A dialog opened from inside it would
            // hold that queue for as long as it is up, so it is opened from the run loop.
            RunLoop.main.perform(inModes: [.common]) {
                self?.say("The test message was not sent.", detail)
            }
        }
    }

    @objc private func showLog() {
        for path in logPaths where FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func say(_ message: String, _ detail: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = detail
        alert.runModal()
    }
}

/// A view that reports a click anywhere on it.
private final class ClickView: NSView {
    var onClick: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }
}
