import AppKit
import UniformTypeIdentifiers

@MainActor
final class MessageWindowController: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let completion: () -> Void
    private var didFinish = false

    init(title: String, message: String, completion: @escaping () -> Void) {
        self.completion = completion
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 160),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        super.init()

        window.title = title
        window.isReleasedWhenClosed = false
        window.delegate = self

        let content = NSView(frame: window.contentLayoutRect)
        let scrollView = NSTextView.scrollableTextView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.autohidesScrollers = true
        if let textView = scrollView.documentView as? NSTextView {
            textView.isEditable = false
            textView.drawsBackground = false
            textView.font = .preferredFont(forTextStyle: .body)
            textView.string = message
            textView.alignment = .center
        }

        let closeButton = NSButton(title: "Close", target: self, action: #selector(closeWindow))
        closeButton.keyEquivalent = "\r"
        closeButton.translatesAutoresizingMaskIntoConstraints = false

        content.addSubview(scrollView)
        content.addSubview(closeButton)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            scrollView.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            scrollView.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            scrollView.bottomAnchor.constraint(equalTo: closeButton.topAnchor, constant: -12),
            closeButton.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -14),
            closeButton.centerXAnchor.constraint(equalTo: content.centerXAnchor)
        ])
        window.contentView = content
    }

    func show() {
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    @objc private func closeWindow() {
        window.close()
    }

    func windowWillClose(_ notification: Notification) {
        guard didFinish == false else { return }
        didFinish = true
        completion()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var isChecking = false
    private var messageWindowController: MessageWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureMainMenu()
        DispatchQueue.main.async { [weak self] in self?.showOpenPanel() }
    }

    private func configureMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "Unquarantine")
        let quitItem = NSMenuItem(
            title: "Quit Unquarantine",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        quitItem.target = NSApp
        appMenu.addItem(quitItem)
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: "File")
        let chooseItem = NSMenuItem(
            title: "Choose Application…",
            action: #selector(chooseApplication(_:)),
            keyEquivalent: "o"
        )
        chooseItem.target = self
        fileMenu.addItem(chooseItem)
        fileMenu.addItem(.separator())

        let closeItem = NSMenuItem(
            title: "Close",
            action: #selector(closeKeyWindow(_:)),
            keyEquivalent: "w"
        )
        closeItem.target = self
        fileMenu.addItem(closeItem)
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        NSApp.mainMenu = mainMenu
    }

    @objc private func chooseApplication(_ sender: Any?) {
        guard !isChecking else { return }
        showOpenPanel()
    }

    @objc private func closeKeyWindow(_ sender: Any?) {
        NSApp.keyWindow?.performClose(sender)
    }

    private func showOpenPanel() {
        NSApp.activate()

        let panel = NSOpenPanel()
        panel.title = "Choose an app to remove from quarantine"
        panel.message = "Select an application. The com.apple.quarantine attribute will be removed recursively."
        panel.prompt = "Open"
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowedContentTypes = [.applicationBundle]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else {
            NSApp.terminate(nil)
            return
        }

        isChecking = true
        Task {
            defer { isChecking = false }
            await process(url)
        }
    }

    private func process(_ url: URL) async {
        let name = url.deletingPathExtension().lastPathComponent
        do {
            let found = try await Task.detached {
                let found = try await Self.hasQuarantineAttribute(in: url)
                if found {
                    try Self.removeQuarantine(from: url)
                }
                return found
            }.value
            let message: String
            if found {
                message = String(localized: "App “\(name)” is out of quarantine")
            } else {
                message = String(localized: "App “\(name)” was not in quarantine")
            }
            showMessageAndTerminate(title: "Unquarantine", message: message)
        } catch {
            showMessageAndTerminate(
                title: String(localized: "Could not check or remove quarantine"),
                message: "\(url.lastPathComponent): \(error.localizedDescription)"
            )
        }
    }

    nonisolated private static func hasQuarantineAttribute(in url: URL) async throws -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        process.arguments = ["-r", "-p", "com.apple.quarantine", url.path]

        let outputPipe = Pipe()
        process.standardOutput = outputPipe
        let diagnostics = Pipe()
        process.standardError = diagnostics
        try process.run()
        let reader = Task.detached {
            diagnostics.fileHandleForReading.readDataToEndOfFile()
        }
        let output = outputPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        // xattr reports a missing attribute for each unmarked bundle entry.
        let errors = String(decoding: await reader.value, as: UTF8.self).split(separator: "\n")
        let onlyMissing = !errors.isEmpty && errors.allSatisfy {
            $0.hasSuffix(": No such xattr: com.apple.quarantine")
        }
        guard process.terminationReason == .exit,
              process.terminationStatus == 0 || (process.terminationStatus == 1 && onlyMissing) else {
            throw NSError(
                domain: "Unquarantine",
                code: Int(process.terminationStatus),
                userInfo: [NSLocalizedDescriptionKey: String(localized: "The quarantine check was inconclusive.")]
            )
        }
        return !output.isEmpty
    }

    nonisolated private static func removeQuarantine(from url: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        process.arguments = ["-dr", "com.apple.quarantine", url.path]

        let errorPipe = Pipe()
        process.standardError = errorPipe
        try process.run()
        let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let message = String(data: errorData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            throw NSError(
                domain: "Unquarantine",
                code: Int(process.terminationStatus),
                userInfo: [NSLocalizedDescriptionKey: message.flatMap { $0.isEmpty ? nil : $0 } ?? "xattr exited with status \(process.terminationStatus)"]
            )
        }
    }

    private func showMessageAndTerminate(title: String, message: String) {
        let controller = MessageWindowController(title: title, message: message) { [weak self] in
            self?.messageWindowController = nil
            NSApp.terminate(nil)
        }
        messageWindowController = controller
        controller.show()
    }
}

@main
struct UnquarantineApp {
    @MainActor
    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.regular)
        application.run()
    }
}
