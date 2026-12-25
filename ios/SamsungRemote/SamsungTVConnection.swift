import Foundation
import Network
import Combine
import Darwin

private extension NSLock {
    func withLock<T>(_ body: () -> T) -> T { lock(); defer { unlock() }; return body() }
}

struct SamsungTV: Identifiable, Hashable {
    let id: String
    let name: String
    let host: String
}

@MainActor
final class RemoteStore: NSObject, ObservableObject {
    enum State: Equatable { case idle, searching, connecting, waitingForApproval, connected, disconnected, failed(String) }

    @Published private(set) var state: State = .idle
    @Published private(set) var televisions: [SamsungTV] = []
    @Published private(set) var lastDiscoveryCount = 0
    @Published private(set) var lastDiscoveryDate: Date?
    @Published var selectedTelevision: SamsungTV?
    @Published private(set) var savedTelevision: SamsungTV?

    private var socket: URLSessionWebSocketTask?
    private lazy var session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
    private var pendingConnection: CheckedContinuation<Void, Error>?
    private var pendingTelevision: SamsungTV?
    private var connecting = false
    private var reconnectTask: Task<Void, Never>?
    private var discoveryTask: Task<Void, Never>?
    private var handshakeTimeoutTask: Task<Void, Never>?

    override init() {
        super.init()
        if let host = UserDefaults.standard.string(forKey: "samsung.lastHost") {
            savedTelevision = SamsungTV(id: host, name: UserDefaults.standard.string(forKey: "samsung.lastName") ?? "Samsung TV", host: host)
        }
    }

    func search() {
        guard state != .searching else { return }
        discoveryTask?.cancel()
        state = .searching
        televisions = []
        discoveryTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let found = await TVDiscovery.find()
            guard !Task.isCancelled else { return }
            televisions = found
            lastDiscoveryCount = found.count
            lastDiscoveryDate = Date()
            state = .idle
            discoveryTask = nil
        }
    }

    func connectToSavedTelevisionIfPossible() async {
        guard selectedTelevision == nil, let television = savedTelevision else {
            if selectedTelevision == nil { search() }
            return
        }
        await connect(to: television)
        if selectedTelevision == nil, !Task.isCancelled {
            search()
        }
    }

    func forget(_ television: SamsungTV?) {
        let television = television ?? savedTelevision
        if let television { UserDefaults.standard.removeObject(forKey: "samsung.token.\(television.host)") }
        UserDefaults.standard.removeObject(forKey: "samsung.lastHost")
        UserDefaults.standard.removeObject(forKey: "samsung.lastName")
        disconnect()
        selectedTelevision = nil
        savedTelevision = nil
    }

    func testConnection() async -> Bool {
        guard let host = (selectedTelevision ?? savedTelevision)?.host,
              let url = URL(string: "http://\(host):8001/api/v2/") else { return false }
        var request = URLRequest(url: url)
        request.timeoutInterval = 2
        guard let (_, response) = try? await URLSession.shared.data(for: request) else { return false }
        return (response as? HTTPURLResponse)?.statusCode == 200
    }

    func connect(to television: SamsungTV) async {
        guard !connecting else { return }
        connecting = true
        defer { connecting = false }
        socket?.cancel()
        socket = nil
        handshakeTimeoutTask?.cancel()
        state = .connecting
        pendingTelevision = television
        UserDefaults.standard.set(television.host, forKey: "samsung.pendingHost")
        var components = URLComponents()
        components.scheme = "wss"
        components.host = television.host
        components.port = 8002
        components.path = "/api/v2/channels/samsung.remote.control"
        var query = [URLQueryItem(name: "name", value: Data("Samsung Remote".utf8).base64EncodedString())]
        if let token = UserDefaults.standard.string(forKey: "samsung.token.\(television.host)") {
            query.append(URLQueryItem(name: "token", value: token))
        }
        components.queryItems = query
        guard let url = components.url else { state = .failed("Invalid TV address"); pendingTelevision = nil; return }
        socket = session.webSocketTask(with: url)
        socket?.resume()
        state = .waitingForApproval
        receive()
        handshakeTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(20))
            guard !Task.isCancelled else { return }
            self?.failConnection(URLError(.timedOut))
        }
        do {
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    pendingConnection = continuation
                }
            } onCancel: {
                Task { @MainActor [weak self] in self?.failConnection(URLError(.cancelled)) }
            }
            selectedTelevision = television
            savedTelevision = television
            UserDefaults.standard.set(television.host, forKey: "samsung.lastHost")
            UserDefaults.standard.set(television.name, forKey: "samsung.lastName")
        } catch {
            state = .failed(error.localizedDescription)
            socket?.cancel()
            socket = nil
            pendingTelevision = nil
        }
        handshakeTimeoutTask?.cancel()
        handshakeTimeoutTask = nil
        UserDefaults.standard.removeObject(forKey: "samsung.pendingHost")
    }

    func send(_ command: RemoteCommand, action: String = "Click") {
        guard state == .connected, socket?.state == .running else {
            if let television = selectedTelevision, state != .connecting, state != .waitingForApproval {
                Task { await connect(to: television) }
            }
            return
        }
        let message: [String: Any] = [
            "method": "ms.remote.control",
            "params": ["Cmd": action, "DataOfCmd": command.samsungKey, "Option": "false", "TypeOfRemote": "SendRemoteKey"]
        ]
        guard let payload = try? JSONSerialization.data(withJSONObject: message), let text = String(data: payload, encoding: .utf8) else { return }
        socket?.send(.string(text)) { [weak self] error in
            if error != nil { Task { @MainActor in self?.state = .disconnected } }
        }
    }

    func begin(_ command: RemoteCommand) { send(command, action: "Press") }
    func end(_ command: RemoteCommand) { send(command, action: "Release") }

    func moveCursor(dx: Int, dy: Int) {
        guard state == .connected, socket?.state == .running else { return }
        let timestampMs = Int(Date().timeIntervalSince1970 * 1000)
        let message: [String: Any] = [
            "method": "ms.remote.control",
            "params": [
                "Cmd": "Move",
                "Position": ["x": dx, "y": dy, "Time": timestampMs],
                "TypeOfRemote": "ProcessMouseDevice"
            ]
        ]
        guard let payload = try? JSONSerialization.data(withJSONObject: message),
              let text = String(data: payload, encoding: .utf8) else { return }
        socket?.send(.string(text), completionHandler: { _ in })
    }

    func mouseClick(right: Bool = false) {
        guard state == .connected, socket?.state == .running else { return }
        let message: [String: Any] = [
            "method": "ms.remote.control",
            "params": [
                "Cmd": right ? "RightClick" : "LeftClick",
                "TypeOfRemote": "ProcessMouseDevice"
            ]
        ]
        guard let payload = try? JSONSerialization.data(withJSONObject: message),
              let text = String(data: payload, encoding: .utf8) else { return }
        socket?.send(.string(text), completionHandler: { _ in })
    }

    func scrollWheel(dx: Int, dy: Int) {
        guard state == .connected, socket?.state == .running else { return }
        let message: [String: Any] = [
            "method": "ms.remote.control",
            "params": [
                "Cmd": "Wheel",
                "Position": ["x": dx, "y": dy],
                "TypeOfRemote": "ProcessMouseDevice"
            ]
        ]
        guard let payload = try? JSONSerialization.data(withJSONObject: message),
              let text = String(data: payload, encoding: .utf8) else { return }
        socket?.send(.string(text), completionHandler: { _ in })
    }

    func sendText(_ text: String) {
        guard state == .connected, socket?.state == .running else { return }
        let encoded = Data(text.utf8).base64EncodedString()
        let message: [String: Any] = [
            "method": "ms.remote.control",
            "params": ["Cmd": encoded, "DataOfCmd": "base64", "TypeOfRemote": "SendInputString"]
        ]
        guard let payload = try? JSONSerialization.data(withJSONObject: message), let text = String(data: payload, encoding: .utf8) else { return }
        socket?.send(.string(text), completionHandler: { _ in })
    }

    func endTextInput() {
        guard state == .connected, socket?.state == .running else { return }
        let message: [String: Any] = ["method": "ms.remote.control", "params": ["TypeOfRemote": "SendInputEnd"]]
        guard let payload = try? JSONSerialization.data(withJSONObject: message), let text = String(data: payload, encoding: .utf8) else { return }
        socket?.send(.string(text), completionHandler: { _ in })
    }

    func disconnect() {
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        state = .disconnected
        pendingConnection?.resume(throwing: URLError(.cancelled))
        pendingConnection = nil
    }

    private func receive() {
        socket?.receive { [weak self] result in
            Task { @MainActor in
                switch result {
                case .success(let message):
                    self?.handle(message)
                    self?.receive()
                case .failure:
                    self?.failConnection(URLError(.networkConnectionLost))
                }
            }
        }
    }

    private func handle(_ message: URLSessionWebSocketTask.Message) {
        let data: Data?
        switch message {
        case .string(let text): data = Data(text.utf8)
        case .data(let value): data = value
        @unknown default: data = nil
        }
        guard let data, let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let event = object["event"] as? String else { return }
        switch event {
        case "ms.channel.connect":
            state = .connected
            if let token = token(in: object) {
                UserDefaults.standard.set(token, forKey: "samsung.token.\(pendingTelevision?.host ?? "")")
            }
            selectedTelevision = pendingTelevision
            pendingConnection?.resume()
            pendingConnection = nil
        case "ms.channel.unauthorized", "ms.channel.timeOut":
            failConnection(URLError(.userAuthenticationRequired))
        default:
            break
        }
    }

    private func token(in object: [String: Any]) -> String? {
        if let value = object["token"] as? String, !value.isEmpty { return value }
        if let data = object["data"] as? String,
           let nested = try? JSONSerialization.jsonObject(with: Data(data.utf8)) as? [String: Any] {
            return token(in: nested)
        }
        if let data = object["data"] as? [String: Any] { return token(in: data) }
        return nil
    }

    private func failConnection(_ error: Error) {
        pendingConnection?.resume(throwing: error)
        pendingConnection = nil
        state = .disconnected
        socket?.cancel()
        socket = nil
        pendingTelevision = nil
    }

    func applicationDidBecomeActive() {
        guard let television = selectedTelevision,
              (state != .connected || socket?.state != .running),
              reconnectTask == nil else { return }
        reconnectTask = Task { @MainActor [weak self] in
            defer { self?.reconnectTask = nil }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let self else { return }
            await self.connect(to: television)
        }
    }

}

private enum TVDiscovery {
    static func find(timeout: TimeInterval = 5) async -> [SamsungTV] {
        async let bonjour = bonjourHosts(timeout: timeout)
        async let ssdp = ssdpHosts(timeout: timeout)
        async let subnet = subnetHosts()
        let candidateHosts = Set(await bonjour + ssdp + subnet)
        var found: [SamsungTV] = []
        let hosts = Array(candidateHosts)
        for start in stride(from: 0, to: hosts.count, by: 12) {
            if Task.isCancelled { break }
            let batch = hosts[start..<min(start + 12, hosts.count)]
            await withTaskGroup(of: SamsungTV?.self) { group in
                for host in batch {
                    group.addTask {
                        guard let url = URL(string: "http://\(host):8001/api/v2/") else { return nil }
                        var request = URLRequest(url: url)
                        request.timeoutInterval = 0.8
                        guard let (data, _) = try? await URLSession.shared.data(for: request),
                              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                              let device = object["device"] as? [String: Any] else { return nil }
                        let name = (object["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (device["modelName"] as? String) ?? "Samsung TV"
                        return SamsungTV(id: host, name: name, host: host)
                    }
                }
                for await television in group { if let television { found.append(television) } }
            }
        }
        return found.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func bonjourHosts(timeout: TimeInterval) async -> [String] {
        let collector = BonjourCollector()
        let browser = NWBrowser(for: .bonjour(type: "_samsungmsf._tcp", domain: nil), using: .tcp)
        let queue = DispatchQueue(label: "SamsungRemote.discovery")
        browser.browseResultsChangedHandler = { results, _ in
            for result in results { collector.resolve(result.endpoint, on: queue) }
        }
        browser.start(queue: queue)
        try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
        browser.cancel()
        try? await Task.sleep(nanoseconds: 500_000_000)
        return collector.hosts
    }

    private static func ssdpHosts(timeout: TimeInterval) async -> [String] {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return [] }
        defer { Darwin.close(fd) }
        var reuse: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))
        var broadcast: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &broadcast, socklen_t(MemoryLayout<Int32>.size))
        let message = "M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 2\r\nST: urn:samsung.com:device:RemoteControlReceiver:1\r\n\r\n"
        var target = sockaddr_in.ipv4("239.255.255.250", port: 1900)
        for _ in 0..<2 {
            _ = withUnsafePointer(to: &target) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(fd, message, message.utf8.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
            }
            usleep(100_000)
        }
        var hosts = Set<String>()
        var buffer = [UInt8](repeating: 0, count: 4096)
        let deadline = Date().addingTimeInterval(timeout)
        while deadline.timeIntervalSinceNow > 0 {
            var pollDescriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            guard poll(&pollDescriptor, 1, max(1, Int32(deadline.timeIntervalSinceNow * 1000))) > 0 else { break }
            var sender = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let count = withUnsafeMutablePointer(to: &sender) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(fd, &buffer, buffer.count, 0, $0, &length) }
            }
            guard count > 0 else { continue }
            let response = String(decoding: buffer.prefix(count), as: UTF8.self)
            if let location = response.split(separator: "\r\n").first(where: { $0.lowercased().hasPrefix("location:") }), let url = URL(string: location.dropFirst(9).trimmingCharacters(in: .whitespaces)), let host = url.host { hosts.insert(host) }
            else { hosts.insert(String(cString: inet_ntoa(sender.sin_addr))) }
        }
        return Array(hosts)
    }

    private static func subnetHosts() async -> [String] {
        guard let address = localIPv4Address(), address.split(separator: ".").count == 4 else { return [] }
        let parts = address.split(separator: ".").map(String.init)
        let prefix = parts.prefix(3).joined(separator: ".")
        return await withTaskGroup(of: String?.self, returning: [String].self) { group in
            for host in 1...254 {
                if Task.isCancelled { break }
                let candidate = "\(prefix).\(host)"
                group.addTask {
                    guard let url = URL(string: "http://\(candidate):8001/api/v2/") else { return nil }
                    var request = URLRequest(url: url)
                    request.timeoutInterval = 0.25
                    guard let (data, response) = try? await URLSession.shared.data(for: request),
                          (response as? HTTPURLResponse)?.statusCode == 200,
                          (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["device"] != nil else { return nil }
                    return candidate
                }
            }
            var found: [String] = []
            for await candidate in group { if let candidate { found.append(candidate) } }
            return found
        }
    }

    private static func localIPv4Address() -> String? {
        var address: String?
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let first = interfaces else { return nil }
        defer { freeifaddrs(interfaces) }
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let interface = pointer.pointee
            guard let name = interface.ifa_name, String(cString: name) == "en0",
                  let interfaceAddress = interface.ifa_addr,
                  interfaceAddress.pointee.sa_family == UInt8(AF_INET) else { continue }
            var value = interfaceAddress.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
            var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            if inet_ntop(AF_INET, &value, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil { address = String(cString: buffer) }
        }
        return address
    }
}

private extension sockaddr_in {
    static func ipv4(_ address: String, port: UInt16) -> sockaddr_in {
        var value = sockaddr_in()
        value.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        value.sin_family = sa_family_t(AF_INET)
        value.sin_port = port.bigEndian
        value.sin_addr.s_addr = inet_addr(address)
        return value
    }
}

private final class BonjourCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var found = Set<String>()
    private var started = Set<String>()
    var hosts: [String] { lock.withLock { Array(found) } }

    func resolve(_ endpoint: NWEndpoint, on queue: DispatchQueue) {
        let key = "\(endpoint)"
        guard lock.withLock({ started.insert(key).inserted }) else { return }
        let connection = NWConnection(to: endpoint, using: .tcp)
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            if case .ready = state, case let .hostPort(host, _)? = connection?.currentPath?.remoteEndpoint {
                let address = "\(host)".split(separator: "%").first.map(String.init) ?? "\(host)"
                self?.lock.withLock { _ = self?.found.insert(address) }
                connection?.cancel()
            } else if case .failed = state { connection?.cancel() }
        }
        connection.start(queue: queue)
    }
}

extension RemoteStore: URLSessionWebSocketDelegate, URLSessionDelegate {
    nonisolated func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) {}

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard error != nil else { return }
        Task { @MainActor in self.state = .disconnected }
    }

    nonisolated func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge, completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let expectedHost = UserDefaults.standard.string(forKey: "samsung.pendingHost")
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           challenge.protectionSpace.port == 8002,
           challenge.protectionSpace.host == expectedHost,
           let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }
}
