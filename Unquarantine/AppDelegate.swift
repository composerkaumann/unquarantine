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

        let content = NSView(frame: window.contentView!.bounds)
        let messageLabel = NSTextField(wrappingLabelWithString: message)
        messageLabel.font = .systemFont(ofSize: 14)
        messageLabel.alignment = .center
        messageLabel.maximumNumberOfLines = 0
        messageLabel.translatesAutoresizingMaskIntoConstraints = false

        let closeButton = NSButton(title: "Close", target: self, action: #selector(closeWindow))
        closeButton.keyEquivalent = "\r"
        closeButton.translatesAutoresizingMaskIntoConstraints = false

        content.addSubview(messageLabel)
        content.addSubview(closeButton)
        NSLayoutConstraint.activate([
            messageLabel.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            messageLabel.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            messageLabel.leadingAnchor.constraint(greaterThanOrEqualTo: content.leadingAnchor, constant: 16),
            messageLabel.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -16),
            messageLabel.widthAnchor.constraint(lessThanOrEqualTo: content.widthAnchor, constant: -32),
            closeButton.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -14),
            closeButton.centerXAnchor.constraint(equalTo: content.centerXAnchor)
        ])
        window.contentView = content
    }

    func show() {
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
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
        showOpenPanel()
    }

    @objc private func closeKeyWindow(_ sender: Any?) {
        NSApp.keyWindow?.performClose(sender)
    }

    private func showOpenPanel() {
        NSApp.activate(ignoringOtherApps: true)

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

        process([url])
    }

    private func process(_ urls: [URL]) {
        let uniqueURLs = Array(Set(urls.map(\.standardizedFileURL)))
        var messages: [String] = []
        var failures: [String] = []

        for url in uniqueURLs {
            let name = url.deletingPathExtension().lastPathComponent

            do {
                if try hasQuarantineAttribute(in: url) {
                    try removeQuarantine(from: url)
                    messages.append("App \"\(name)\" is out of quarantine")
                } else {
                    messages.append("App \"\(name)\" was not in quarantine")
                }
            } catch {
                failures.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }

        if failures.isEmpty == false {
            showMessageAndTerminate(title: "Could not check or remove quarantine", message: failures.joined(separator: "\n"))
            return
        }

        showMessageAndTerminate(title: "Unquarantine", message: messages.joined(separator: "\n"))
    }

    private func hasQuarantineAttribute(in url: URL) throws -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        process.arguments = ["-r", "-p", "com.apple.quarantine", url.path]

        let outputPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        let output = outputPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return output.isEmpty == false
    }

    private func removeQuarantine(from url: URL) throws {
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
                userInfo: [NSLocalizedDescriptionKey: message?.isEmpty == false ? message! : "xattr exited with status \(process.terminationStatus)"]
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
