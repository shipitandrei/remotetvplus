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
    @Published var selectedTelevision: SamsungTV?

    private var socket: URLSessionWebSocketTask?
    private lazy var session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
    private var pendingConnection: CheckedContinuation<Void, Error>?
    private var pendingTelevision: SamsungTV?

    override init() {
        super.init()
    }

    func search() {
        state = .searching
        televisions = []
        Task { @MainActor in
            let found = await TVDiscovery.find()
            televisions = found
            state = .idle
        }
    }

    func connect(to television: SamsungTV) async {
        state = .connecting
        pendingTelevision = television
        var components = URLComponents()
        components.scheme = "wss"
        components.host = television.host
        components.port = 8002
        components.path = "/api/v2/channels/samsung.remote.control"
        components.queryItems = [URLQueryItem(name: "name", value: Data("Samsung Remote".utf8).base64EncodedString())]
        guard let url = components.url else { state = .failed("Invalid TV address"); pendingTelevision = nil; return }
        socket = session.webSocketTask(with: url)
        socket?.resume()
        state = .waitingForApproval
        receive()
        do {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                pendingConnection = continuation
            }
            selectedTelevision = television
        } catch {
            state = .failed(error.localizedDescription)
            socket?.cancel()
            socket = nil
            pendingTelevision = nil
        }
    }

    func send(_ command: RemoteCommand) {
        guard state == .connected else { return }
        let message: [String: Any] = [
            "method": "ms.remote.control",
            "params": ["Cmd": "Click", "DataOfCmd": command.samsungKey, "Option": "false", "TypeOfRemote": "SendRemoteKey"]
        ]
        guard let payload = try? JSONSerialization.data(withJSONObject: message), let text = String(data: payload, encoding: .utf8) else { return }
        socket?.send(.string(text)) { [weak self] error in
            if error != nil { Task { @MainActor in self?.state = .disconnected } }
        }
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
            pendingConnection?.resume()
            pendingConnection = nil
        case "ms.channel.unauthorized", "ms.channel.timeOut":
            failConnection(URLError(.userAuthenticationRequired))
        default:
            break
        }
    }

    private func failConnection(_ error: Error) {
        pendingConnection?.resume(throwing: error)
        pendingConnection = nil
        state = .disconnected
        socket?.cancel()
        socket = nil
        pendingTelevision = nil
    }

}

private enum TVDiscovery {
    static func find(timeout: TimeInterval = 5) async -> [SamsungTV] {
        async let bonjour = bonjourHosts(timeout: timeout)
        async let ssdp = ssdpHosts(timeout: timeout)
        let hosts = Set(await bonjour + ssdp)
        return await withTaskGroup(of: SamsungTV?.self) { group in
            for host in hosts {
                group.addTask {
                    guard let url = URL(string: "http://\(host):8001/api/v2/") else { return nil }
                    guard let (data, _) = try? await URLSession.shared.data(from: url),
                          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                          let device = object["device"] as? [String: Any]
                    else { return SamsungTV(id: host, name: "Samsung TV", host: host) }
                    let name = (object["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (device["modelName"] as? String) ?? "Samsung TV"
                    return SamsungTV(id: host, name: name, host: host)
                }
            }
            var found: [SamsungTV] = []
            for await television in group { if let television { found.append(television) } }
            return found.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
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
        return collector.hosts
    }

    private static func ssdpHosts(timeout: TimeInterval) async -> [String] {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return [] }
        defer { Darwin.close(fd) }
        var reuse: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))
        let message = "M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 2\r\nST: urn:samsung.com:device:RemoteControlReceiver:1\r\n\r\n"
        var target = sockaddr_in.ipv4("239.255.255.250", port: 1900)
        _ = withUnsafePointer(to: &target) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(fd, message, message.utf8.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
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
        if let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }
}
