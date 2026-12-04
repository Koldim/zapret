import Foundation
import AppKit

@MainActor
final class EngineController: ObservableObject {
    enum Health {
        case idle
        case starting
        case stopping
        case running
        case failed
    }

    @Published private(set) var isRunning = false
    @Published private(set) var isBusy = false
    @Published private(set) var health: Health = .idle
    @Published private(set) var statusTitle = "Готов к запуску"
    @Published private(set) var statusDetail = "Включите, чтобы открыть Steam Store и Community без VPN."
    @Published private(set) var lastError: String?

    private var process: Process?
    private var pacServer: PacServer?
    private let listenHost = "127.0.0.1"
    private let listenPort = 18080
    private let pacPort: UInt16 = 18081
    private let logURL: URL
    private var steamTestTask: Task<Void, Never>?

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Zapret", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        logURL = support.appendingPathComponent("spoofdpi.log")

        refreshStatus()
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            Task { @MainActor in
                await self?.forceStop()
            }
        }
    }

    func refreshStatus() {
        if isProcessAlive() {
            isRunning = true
            health = .running
            statusTitle = "Работает"
            statusDetail = "Системный прокси направлен через SpoofDPI."
        } else {
            isRunning = false
            if health != .failed {
                health = .idle
                statusTitle = "Готов к запуску"
                statusDetail = "Включите, чтобы открыть Steam Store и Community без VPN."
            }
        }
    }

    func setEnabled(_ enabled: Bool) async {
        if enabled {
            await start()
        } else {
            await stop()
        }
    }

    func testSteam() async {
        guard isRunning else { return }
        statusDetail = "Проверяю store.steampowered.com…"
        let ok = await probeSteam()
        if ok {
            statusTitle = "Steam доступен"
            statusDetail = "store.steampowered.com отвечает. Можно открывать Steam."
            lastError = nil
        } else {
            statusTitle = "Steam пока не открывается"
            statusDetail = "Прокси запущен, но проверка не прошла. Перезапустите Steam или попробуйте ещё раз."
        }
    }

    private func start() async {
        guard !isBusy else { return }
        if isRunning && isProcessAlive() { return }

        isBusy = true
        health = .starting
        lastError = nil
        statusTitle = "Запуск…"
        statusDetail = "Поднимаю SpoofDPI и системный прокси."

        do {
            await stopExistingEngine()
            try clearSystemProxy()

            guard let binary = resolveSpoofDPI() else {
                throw EngineError.missingBinary
            }

            let proc = Process()
            proc.executableURL = binary
            proc.arguments = [
                "--no-tui",
                "--dns-mode", "https",
                "--dns-https-url", "https://cloudflare-dns.com/dns-query",
                "--https-split-mode", "sni",
                "--listen-addr", "\(listenHost):\(listenPort)",
                "--log-level", "info"
            ]
            proc.currentDirectoryURL = logURL.deletingLastPathComponent()

            FileManager.default.createFile(atPath: logURL.path, contents: nil)
            let logHandle = try FileHandle(forWritingTo: logURL)
            proc.standardOutput = logHandle
            proc.standardError = logHandle

            proc.terminationHandler = { [weak self] _ in
                Task { @MainActor in
                    self?.handleUnexpectedExit()
                }
            }

            try proc.run()
            process = proc

            let ready = await waitUntilListening(timeoutSeconds: 5)
            guard ready else {
                proc.terminate()
                throw EngineError.startTimeout
            }

            let pac = try PacServer(proxyHost: listenHost, proxyPort: listenPort, pacPort: pacPort)
            pac.start()
            pacServer = pac
            try applySelectiveProxy(pacURL: pac.pacURL)

            try await Task.sleep(nanoseconds: 300_000_000)

            isRunning = true
            health = .running
            statusTitle = "Работает"
            statusDetail = "Store через обход, загрузки Steam — напрямую."
            lastError = nil

            steamTestTask?.cancel()
            steamTestTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 800_000_000)
                await self?.testSteam()
            }
        } catch {
            health = .failed
            isRunning = false
            statusTitle = "Не удалось запустить"
            statusDetail = "Проверьте, что spoofdpi установлен через Homebrew."
            lastError = error.localizedDescription
            pacServer?.stop()
            pacServer = nil
            try? clearSystemProxy()
            process = nil
        }

        isBusy = false
    }

    private func stop() async {
        guard !isBusy else { return }
        isBusy = true
        health = .stopping
        statusTitle = "Остановка…"
        statusDetail = "Выключаю прокси и возвращаю сеть."

        await forceStop()

        isRunning = false
        health = .idle
        statusTitle = "Выключено"
        statusDetail = "Сеть снова напрямую. Steam может снова быть недоступен."
        lastError = nil
        isBusy = false
    }

    private func forceStop() async {
        steamTestTask?.cancel()
        steamTestTask = nil

        if let process, process.isRunning {
            process.terminationHandler = nil
            process.terminate()
            for _ in 0..<20 {
                if !process.isRunning { break }
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            if process.isRunning {
                process.interrupt()
            }
        }
        process = nil

        pacServer?.stop()
        pacServer = nil

        await stopExistingEngine()
        try? clearSystemProxy()
    }

    private func handleUnexpectedExit() {
        guard isRunning else { return }
        process = nil
        pacServer?.stop()
        pacServer = nil
        isRunning = false
        health = .failed
        statusTitle = "Остановился сам"
        statusDetail = "Процесс SpoofDPI завершился. Сеть очищена."
        try? clearSystemProxy()
    }

    private func applySelectiveProxy(pacURL: String) throws {
        let services = listNetworkServices()
        var applied = false
        for service in services {
            let setURL = runNetworksetup(["-setautoproxyurl", service, pacURL])
            let setOn = runNetworksetup(["-setautoproxystate", service, "on"])
            if setURL == 0 && setOn == 0 {
                applied = true
            }
        }
        if !applied {
            throw EngineError.proxyConfigFailed
        }
    }

    private func resolveSpoofDPI() -> URL? {
        let candidates = [
            "/opt/homebrew/bin/spoofdpi",
            "/usr/local/bin/spoofdpi"
        ]
        for path in candidates {
            if FileManager.default.isExecutableFile(atPath: path) {
                return URL(fileURLWithPath: path)
            }
        }

        let which = Process()
        which.executableURL = URL(fileURLWithPath: "/usr/bin/which")
        which.arguments = ["spoofdpi"]
        let pipe = Pipe()
        which.standardOutput = pipe
        which.standardError = Pipe()
        do {
            try which.run()
            which.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            if let path = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !path.isEmpty,
               FileManager.default.isExecutableFile(atPath: path) {
                return URL(fileURLWithPath: path)
            }
        } catch {
            return nil
        }
        return nil
    }

    private func isProcessAlive() -> Bool {
        if let process, process.isRunning { return true }
        return pgrepSpoofDPI() != nil
    }

    private func pgrepSpoofDPI() -> [Int32]? {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        task.arguments = ["-f", "spoofdpi.*--listen-addr \(listenHost):\(listenPort)"]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = Pipe()
        do {
            try task.run()
            task.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            guard let text = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else { return nil }
            let pids = text.split(whereSeparator: \.isNewline).compactMap { Int32($0) }
            return pids.isEmpty ? nil : pids
        } catch {
            return nil
        }
    }

    private func stopExistingEngine() async {
        if let pids = pgrepSpoofDPI() {
            for pid in pids {
                kill(pid, SIGTERM)
            }
            try? await Task.sleep(nanoseconds: 300_000_000)
            if let still = pgrepSpoofDPI() {
                for pid in still {
                    kill(pid, SIGKILL)
                }
            }
        }
    }

    private func waitUntilListening(timeoutSeconds: Double) async -> Bool {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while Date() < deadline {
            if isPortOpen() { return true }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return isPortOpen()
    }

    private func isPortOpen() -> Bool {
        let sock = socket(AF_INET, SOCK_STREAM, 0)
        guard sock >= 0 else { return false }
        defer { close(sock) }

        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(listenPort).bigEndian
        addr.sin_addr.s_addr = inet_addr(listenHost)

        let result = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(sock, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return result == 0
    }

    private func clearSystemProxy() throws {
        let services = listNetworkServices()
        for service in services {
            _ = runNetworksetup(["-setautoproxystate", service, "off"])
            _ = runNetworksetup(["-setwebproxystate", service, "off"])
            _ = runNetworksetup(["-setsecurewebproxystate", service, "off"])
            _ = runNetworksetup(["-setsocksfirewallproxystate", service, "off"])
        }
    }

    private func listNetworkServices() -> [String] {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/networksetup")
        task.arguments = ["-listallnetworkservices"]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = Pipe()
        do {
            try task.run()
            task.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            guard let text = String(data: data, encoding: .utf8) else { return ["Wi-Fi"] }
            return text
                .split(whereSeparator: \.isNewline)
                .map(String.init)
                .filter { !$0.isEmpty && !$0.hasPrefix("An asterisk") }
        } catch {
            return ["Wi-Fi"]
        }
    }

    @discardableResult
    private func runNetworksetup(_ args: [String]) -> Int32 {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/networksetup")
        task.arguments = args
        task.standardOutput = Pipe()
        task.standardError = Pipe()
        do {
            try task.run()
            task.waitUntilExit()
            return task.terminationStatus
        } catch {
            return -1
        }
    }

    private func probeSteam() async -> Bool {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let task = Process()
                task.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
                task.arguments = [
                    "-sI",
                    "--max-time", "12",
                    "-x", "http://\(self.listenHost):\(self.listenPort)",
                    "https://store.steampowered.com"
                ]
                let pipe = Pipe()
                task.standardOutput = pipe
                task.standardError = Pipe()
                do {
                    try task.run()
                    task.waitUntilExit()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    let text = String(data: data, encoding: .utf8) ?? ""
                    continuation.resume(returning: text.contains("HTTP/") && (text.contains("200") || text.contains("301") || text.contains("302")))
                } catch {
                    continuation.resume(returning: false)
                }
            }
        }
    }
}

enum EngineError: LocalizedError {
    case missingBinary
    case startTimeout
    case proxyConfigFailed

    var errorDescription: String? {
        switch self {
        case .missingBinary:
            return "spoofdpi не найден. Установите: brew install spoofdpi"
        case .startTimeout:
            return "SpoofDPI не открыл порт вовремя."
        case .proxyConfigFailed:
            return "Не удалось настроить системный прокси."
        }
    }
}
