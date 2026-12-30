import AppKit
import Foundation

// MARK: - Version compare

enum DeskCarVersion {
    static var current: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "0.0.0"
    }

    /// Strip a leading "v" and any pre-release suffix, then compare dotted integers.
    static func normalize(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.lowercased().hasPrefix("v") { s = String(s.dropFirst()) }
        if let dash = s.firstIndex(of: "-") { s = String(s[..<dash]) }
        return s
    }

    static func components(_ raw: String) -> [Int] {
        normalize(raw).split(separator: ".").map { part in
            Int(part.filter(\.isNumber)) ?? 0
        }
    }

    static func isNewer(_ latest: String, than current: String) -> Bool {
        let a = components(latest)
        let b = components(current)
        let n = max(a.count, b.count)
        for i in 0..<n {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }
}

// MARK: - GitHub release

struct DeskCarRelease {
    let tag: String
    let version: String
    let notes: String
    let zipURL: URL
}

enum UpdateError: LocalizedError {
    case noInternet
    case rateLimited
    case badResponse(String)
    case missingAsset
    case downloadFailed(String)
    case extractFailed
    case invalidApp
    case translocated
    case notWritable(String)
    case helperFailed(String)

    var errorDescription: String? {
        switch self {
        case .noInternet:
            return "DeskDrift could not reach GitHub. Check your internet connection and try again."
        case .rateLimited:
            return "GitHub is temporarily limiting update checks. Wait a few minutes and try again."
        case .badResponse(let detail):
            return "GitHub returned an unexpected response while checking for updates.\n\n\(detail)"
        case .missingAsset:
            return "The latest GitHub Release does not include DeskDrift.zip, so DeskDrift cannot install it automatically."
        case .downloadFailed(let detail):
            return "DeskDrift could not download the update.\n\n\(detail)"
        case .extractFailed:
            return "DeskDrift downloaded the update but could not unzip it."
        case .invalidApp:
            return "The downloaded update did not contain a valid DeskDrift app."
        case .translocated:
            return "macOS is running DeskDrift from a temporary location. Move DeskDrift.app (or DeskCar.app) to your Applications folder, open it from there, then check for updates again."
        case .notWritable(let path):
            return "DeskDrift cannot replace the app at:\n\(path)\n\nMove the app to a folder you can write to (such as Applications), then try again. You can also download the latest DeskDrift.zip from GitHub and replace the app yourself."
        case .helperFailed(let detail):
            return "DeskDrift downloaded the update but could not start the installer.\n\n\(detail)"
        }
    }
}

// MARK: - Updater

final class Updater: NSObject {
    static let shared = Updater()

    static let latestAPI = URL(string: "https://api.github.com/repos/peterfnau1/DeskDrift/releases/latest")!
    static let expectedBundleID = "com.peternau.deskcar"
    static let preferredZipAssetName = "DeskDrift.zip"
    static let legacyZipAssetNames = ["DesktopDrift.zip", "DeskCar.zip"]
    static let preferredAppName = "DeskDrift.app"
    static let legacyAppNames = ["Desktop Drift.app", "DeskCar.app"]

    weak var menuItem: NSMenuItem?
    private(set) var availableVersion: String?
    private var busy = false
    private var progressPanel: NSPanel?
    private var progressLabel: NSTextField?

    private lazy var session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 180
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpAdditionalHeaders = [
            "User-Agent": "DeskDrift/\(DeskCarVersion.current) (macOS)",
            "Accept": "application/vnd.github+json"
        ]
        return URLSession(configuration: cfg)
    }()

    func checkSilently() {
        fetchLatest { [weak self] result in
            guard let self else { return }
            if case .success(let release) = result {
                if DeskCarVersion.isNewer(release.version, than: DeskCarVersion.current) {
                    self.availableVersion = release.version
                } else {
                    self.availableVersion = nil
                }
                self.refreshMenuTitle()
            }
        }
    }

    func checkFromMenu() {
        guard !busy else { return }
        setBusy(true, title: "Checking for Updates…")
        fetchLatest { [weak self] result in
            guard let self else { return }
            self.setBusy(false)
            switch result {
            case .failure(let error):
                self.presentError(error)
            case .success(let release):
                if DeskCarVersion.isNewer(release.version, than: DeskCarVersion.current) {
                    self.availableVersion = release.version
                    self.refreshMenuTitle()
                    self.promptToInstall(release)
                } else {
                    self.availableVersion = nil
                    self.refreshMenuTitle()
                    self.presentUpToDate()
                }
            }
        }
    }

    func refreshMenuTitle() {
        guard let item = menuItem, !busy else { return }
        if let v = availableVersion {
            item.title = "Check for Updates… (v\(v) available)"
        } else {
            item.title = "Check for Updates…"
        }
        item.isEnabled = true
    }

    // MARK: Fetch

    private func fetchLatest(completion: @escaping (Result<DeskCarRelease, UpdateError>) -> Void) {
        var request = URLRequest(url: Self.latestAPI)
        request.httpMethod = "GET"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        session.dataTask(with: request) { data, response, error in
            let finish: (Result<DeskCarRelease, UpdateError>) -> Void = { result in
                DispatchQueue.main.async { completion(result) }
            }
            if let error = error as NSError? {
                if error.domain == NSURLErrorDomain {
                    finish(.failure(.noInternet))
                } else {
                    finish(.failure(.badResponse(error.localizedDescription)))
                }
                return
            }
            guard let http = response as? HTTPURLResponse else {
                finish(.failure(.badResponse("No HTTP response.")))
                return
            }
            if http.statusCode == 403 || http.statusCode == 429 {
                finish(.failure(.rateLimited))
                return
            }
            if http.statusCode == 404 {
                finish(.failure(.badResponse("No GitHub Release was found.")))
                return
            }
            guard (200..<300).contains(http.statusCode), let data else {
                finish(.failure(.badResponse("HTTP \(http.statusCode).")))
                return
            }
            do {
                finish(.success(try Self.parseRelease(data)))
            } catch let err as UpdateError {
                finish(.failure(err))
            } catch {
                finish(.failure(.badResponse(error.localizedDescription)))
            }
        }.resume()
    }

    static func parseRelease(_ data: Data) throws -> DeskCarRelease {
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw UpdateError.badResponse("The release listing was not valid JSON.")
        }
        guard let tag = obj["tag_name"] as? String, !tag.isEmpty else {
            throw UpdateError.badResponse("The latest release has no version tag.")
        }
        let notes = (obj["body"] as? String) ?? ""
        let assets = obj["assets"] as? [[String: Any]] ?? []
        guard let zip = selectZipAsset(assets),
              let urlString = zip["browser_download_url"] as? String,
              let zipURL = URL(string: urlString) else {
            throw UpdateError.missingAsset
        }
        guard zipURL.scheme == "https",
              let host = zipURL.host?.lowercased(),
              host == "github.com" || host.hasSuffix(".github.com") || host == "objects.githubusercontent.com" else {
            throw UpdateError.missingAsset
        }
        return DeskCarRelease(tag: tag, version: DeskCarVersion.normalize(tag), notes: notes, zipURL: zipURL)
    }

    /// Prefer DeskDrift.zip, then DesktopDrift.zip, then DeskCar.zip, then the first .zip asset on the release.
    static func selectZipAsset(_ assets: [[String: Any]]) -> [String: Any]? {
        let named: (String) -> [String: Any]? = { wanted in
            assets.first { ($0["name"] as? String) == wanted }
        }
        if let preferred = named(preferredZipAssetName) { return preferred }
        for legacyName in legacyZipAssetNames {
            if let legacy = named(legacyName) { return legacy }
        }
        return assets.first { (($0["name"] as? String) ?? "").lowercased().hasSuffix(".zip") }
    }

    // MARK: Alerts

    private func presentUpToDate() {
        let alert = NSAlert()
        alert.messageText = "You're up to date"
        alert.informativeText = "DeskDrift \(DeskCarVersion.current) is the latest version."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        runAlert(alert)
    }

    private func promptToInstall(_ release: DeskCarRelease) {
        let alert = NSAlert()
        alert.messageText = "DeskDrift \(release.version) is available"
        var info = "You have DeskDrift \(DeskCarVersion.current)."
        let notes = Self.trimmedNotes(release.notes)
        if !notes.isEmpty {
            info += "\n\n\(notes)"
        }
        info += "\n\nDeskDrift will download the update, replace this copy, and relaunch."
        alert.informativeText = info
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Update & Relaunch")
        alert.addButton(withTitle: "Cancel")
        if runAlert(alert) == .alertFirstButtonReturn {
            install(release)
        }
    }

    private func presentError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "Could not update DeskDrift"
        alert.informativeText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        runAlert(alert)
    }

    @discardableResult
    private func runAlert(_ alert: NSAlert) -> NSApplication.ModalResponse {
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal()
    }

    static func trimmedNotes(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let limit = 700
        if trimmed.count <= limit { return trimmed }
        let idx = trimmed.index(trimmed.startIndex, offsetBy: limit)
        return String(trimmed[..<idx]).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    // MARK: Install

    private func install(_ release: DeskCarRelease) {
        guard !busy else { return }
        let currentApp = Bundle.main.bundleURL
        if currentApp.path.contains("/AppTranslocation/") {
            presentError(UpdateError.translocated)
            return
        }
        guard currentApp.pathExtension == "app" else {
            presentError(UpdateError.notWritable(currentApp.path))
            return
        }
        let parent = currentApp.deletingLastPathComponent()
        if !FileManager.default.isWritableFile(atPath: parent.path) {
            presentError(UpdateError.notWritable(currentApp.path))
            return
        }

        setBusy(true, title: "Downloading Update…")
        showProgress("Downloading DeskDrift \(release.version)…")

        downloadZip(release.zipURL) { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let error):
                self.hideProgress()
                self.setBusy(false)
                self.presentError(error)
            case .success(let zipFile):
                self.progressLabel?.stringValue = "Installing DeskDrift \(release.version)…"
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        let staged = try self.stageUpdate(zipFile: zipFile, currentApp: currentApp)
                        DispatchQueue.main.async {
                            self.progressLabel?.stringValue = "Relaunching DeskDrift…"
                            do {
                                try self.launchHelper(currentApp: currentApp, stagedApp: staged)
                                NSApp.terminate(nil)
                            } catch {
                                try? FileManager.default.removeItem(at: staged)
                                self.hideProgress()
                                self.setBusy(false)
                                self.presentError(error)
                            }
                        }
                    } catch {
                        try? FileManager.default.removeItem(at: zipFile.deletingLastPathComponent())
                        DispatchQueue.main.async {
                            self.hideProgress()
                            self.setBusy(false)
                            self.presentError(error)
                        }
                    }
                }
            }
        }
    }

    private func downloadZip(_ url: URL, completion: @escaping (Result<URL, UpdateError>) -> Void) {
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        session.downloadTask(with: request) { tempURL, response, error in
            let finish: (Result<URL, UpdateError>) -> Void = { result in
                DispatchQueue.main.async { completion(result) }
            }
            if let error {
                finish(.failure(.downloadFailed(error.localizedDescription)))
                return
            }
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                if http.statusCode == 403 || http.statusCode == 429 {
                    finish(.failure(.rateLimited))
                } else {
                    finish(.failure(.downloadFailed("HTTP \(http.statusCode).")))
                }
                return
            }
            guard let tempURL else {
                finish(.failure(.downloadFailed("The download did not produce a file.")))
                return
            }
            do {
                let dir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("DeskCarUpdate-\(UUID().uuidString)", isDirectory: true)
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let zipName = url.lastPathComponent.lowercased().hasSuffix(".zip") ? url.lastPathComponent : Self.preferredZipAssetName
                let zipFile = dir.appendingPathComponent(zipName)
                if FileManager.default.fileExists(atPath: zipFile.path) {
                    try FileManager.default.removeItem(at: zipFile)
                }
                try FileManager.default.moveItem(at: tempURL, to: zipFile)
                finish(.success(zipFile))
            } catch {
                finish(.failure(.downloadFailed(error.localizedDescription)))
            }
        }.resume()
    }

    /// Unzip, verify the .app bundle, copy it next to the running app, and return the staged bundle URL.
    private func stageUpdate(zipFile: URL, currentApp: URL) throws -> URL {
        let workDir = zipFile.deletingLastPathComponent()
        let extractDir = workDir.appendingPathComponent("extract", isDirectory: true)
        try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)

        do {
            try runTool("/usr/bin/ditto", ["-xk", zipFile.path, extractDir.path])
        } catch {
            do {
                try runTool("/usr/bin/unzip", ["-oq", zipFile.path, "-d", extractDir.path])
            } catch {
                try? FileManager.default.removeItem(at: workDir)
                throw UpdateError.extractFailed
            }
        }

        guard let newApp = findAppBundle(in: extractDir) else {
            try? FileManager.default.removeItem(at: workDir)
            throw UpdateError.invalidApp
        }
        do {
            try verifyApp(newApp)
        } catch {
            try? FileManager.default.removeItem(at: workDir)
            throw error
        }

        let parent = currentApp.deletingLastPathComponent()
        let staged = parent.appendingPathComponent(".DeskDrift.app.update")
        if FileManager.default.fileExists(atPath: staged.path) {
            try FileManager.default.removeItem(at: staged)
        }
        do {
            try runTool("/usr/bin/ditto", [newApp.path, staged.path])
        } catch {
            try? FileManager.default.removeItem(at: workDir)
            throw UpdateError.notWritable(currentApp.path)
        }
        do {
            try verifyApp(staged)
        } catch {
            try? FileManager.default.removeItem(at: staged)
            try? FileManager.default.removeItem(at: workDir)
            throw error
        }
        try? runTool("/usr/bin/xattr", ["-dr", "com.apple.quarantine", staged.path])
        try? FileManager.default.removeItem(at: workDir)
        return staged
    }

    private func findAppBundle(in directory: URL) -> URL? {
        let fm = FileManager.default
        for name in [Self.preferredAppName] + Self.legacyAppNames {
            let direct = directory.appendingPathComponent(name)
            if fm.fileExists(atPath: direct.path) { return direct }
        }
        guard let enumerator = fm.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return nil }
        var firstApp: URL?
        for case let url as URL in enumerator {
            if ([Self.preferredAppName] + Self.legacyAppNames).contains(url.lastPathComponent) {
                return url
            }
            if url.pathExtension == "app" {
                if firstApp == nil { firstApp = url }
                enumerator.skipDescendants()
            }
        }
        return firstApp
    }

    private func verifyApp(_ app: URL) throws {
        let fm = FileManager.default
        let plist = app.appendingPathComponent("Contents/Info.plist")
        guard fm.fileExists(atPath: plist.path),
              let info = NSDictionary(contentsOf: plist),
              let ident = info["CFBundleIdentifier"] as? String,
              ident == Self.expectedBundleID else {
            throw UpdateError.invalidApp
        }
        let executable = (info["CFBundleExecutable"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let exeName = (executable?.isEmpty == false) ? executable! : "DeskCar"
        let exe = app.appendingPathComponent("Contents/MacOS/\(exeName)")
        guard fm.isExecutableFile(atPath: exe.path) else {
            throw UpdateError.invalidApp
        }
    }

    private func launchHelper(currentApp: URL, stagedApp: URL) throws {
        let workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DeskCarRelaunch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        let script = workDir.appendingPathComponent("install.sh")
        let log = workDir.appendingPathComponent("install.log")
        try Self.helperScript.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let pid = String(ProcessInfo.processInfo.processIdentifier)
        let command = [
            "/usr/bin/nohup",
            "/bin/bash",
            Self.shellEscape(script.path),
            Self.shellEscape(pid),
            Self.shellEscape(currentApp.path),
            Self.shellEscape(stagedApp.path),
            Self.shellEscape(workDir.path),
            Self.shellEscape(log.path),
            ">/dev/null",
            "2>&1",
            "&"
        ].joined(separator: " ")

        let launcher = Process()
        launcher.executableURL = URL(fileURLWithPath: "/bin/bash")
        launcher.arguments = ["-c", command]
        launcher.standardOutput = FileHandle.nullDevice
        launcher.standardError = FileHandle.nullDevice
        do {
            try launcher.run()
            launcher.waitUntilExit()
        } catch {
            throw UpdateError.helperFailed(error.localizedDescription)
        }
        if launcher.terminationStatus != 0 {
            throw UpdateError.helperFailed("The installer helper exited with status \(launcher.terminationStatus).")
        }
    }

    private static let helperScript = """
    #!/bin/bash
    set -u
    PID="$1"
    DEST="$2"
    STAGED="$3"
    WORKDIR="$4"
    LOG="$5"
    exec >>"$LOG" 2>&1
    echo "DeskDrift updater starting $(date) pid=$PID dest=$DEST"

    for i in $(seq 1 150); do
      if ! kill -0 "$PID" 2>/dev/null; then
        break
      fi
      sleep 0.1
    done

    if kill -0 "$PID" 2>/dev/null; then
      echo "DeskDrift is still running; leaving the current app in place."
      exit 1
    fi

    sleep 0.25

    BACKUP="${DEST}.deskcar-backup"
    rm -rf "$BACKUP"

    if [ -e "$DEST" ]; then
      if ! mv "$DEST" "$BACKUP"; then
        echo "Could not move the current app aside."
        /usr/bin/open "$DEST" >/dev/null 2>&1 || true
        exit 1
      fi
    fi

    if ! mv "$STAGED" "$DEST"; then
      echo "Could not install the new app; restoring the previous copy."
      if [ -e "$BACKUP" ]; then
        mv "$BACKUP" "$DEST"
      fi
      /usr/bin/open "$DEST" >/dev/null 2>&1 || true
      exit 1
    fi

    /usr/bin/xattr -dr com.apple.quarantine "$DEST" >/dev/null 2>&1 || true
    if [ -d "$DEST/Contents/MacOS" ]; then
      chmod +x "$DEST/Contents/MacOS/"* >/dev/null 2>&1 || true
    fi
    rm -rf "$BACKUP"
    /usr/bin/open "$DEST"
    echo "Update complete"
    """

    private static func shellEscape(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private func runTool(_ launchPath: String, _ arguments: [String]) throws {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: launchPath)
        proc.arguments = arguments
        proc.standardOutput = FileHandle.nullDevice
        let err = Pipe()
        proc.standardError = err
        try proc.run()
        proc.waitUntilExit()
        if proc.terminationStatus != 0 {
            throw UpdateError.extractFailed
        }
    }

    // MARK: UI helpers

    private func setBusy(_ value: Bool, title: String? = nil) {
        busy = value
        guard let item = menuItem else { return }
        if value {
            item.title = title ?? "Updating DeskDrift…"
            item.isEnabled = false
        } else {
            refreshMenuTitle()
        }
    }

    private func showProgress(_ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        if progressPanel == nil {
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 320, height: 92),
                styleMask: [.titled, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.title = "Updating DeskDrift"
            panel.isFloatingPanel = true
            panel.level = .floating
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            let content = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 92))
            let spinner = NSProgressIndicator(frame: NSRect(x: 20, y: 36, width: 24, height: 24))
            spinner.style = .spinning
            spinner.startAnimation(nil)
            content.addSubview(spinner)
            let label = NSTextField(labelWithString: text)
            label.frame = NSRect(x: 54, y: 34, width: 246, height: 28)
            label.lineBreakMode = .byTruncatingTail
            content.addSubview(label)
            panel.contentView = content
            progressPanel = panel
            progressLabel = label
        }
        progressLabel?.stringValue = text
        if let panel = progressPanel {
            if let screen = NSScreen.main {
                let f = screen.visibleFrame
                panel.setFrameOrigin(CGPoint(x: f.midX - panel.frame.width / 2, y: f.midY - panel.frame.height / 2))
            }
            panel.orderFrontRegardless()
        }
    }

    private func hideProgress() {
        progressPanel?.orderOut(nil)
    }
}
