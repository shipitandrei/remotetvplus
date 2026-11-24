import Foundation
import Network
import Combine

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

    private let browser = NWBrowser(for: .bonjour(type: "_samsungmsf._tcp", domain: nil), using: .tcp)
    private var socket: URLSessionWebSocketTask?
    private lazy var session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)

    override init() {
        super.init()
    }

    func search() {
        state = .searching
        televisions = []
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            Task { @MainActor in
                self?.televisions = results.compactMap(Self.television(from:))
            }
        }
        browser.stateUpdateHandler = { [weak self] state in
            if case .failed(let error) = state { Task { @MainActor in self?.state = .failed(error.localizedDescription) } }
        }
        browser.start(queue: .main)
    }

    func connect(to television: SamsungTV) {
        browser.cancel()
        selectedTelevision = television
        state = .connecting
        var components = URLComponents()
        components.scheme = "wss"
        components.host = television.host
        components.port = 8002
        components.path = "/api/v2/channels/samsung.remote.control"
        components.queryItems = [URLQueryItem(name: "name", value: Data("Samsung Remote".utf8).base64EncodedString())]
        guard let url = components.url else { state = .failed("Invalid TV address"); return }
        socket = session.webSocketTask(with: url)
        socket?.resume()
        state = .waitingForApproval
        receive()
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
    }

    private func receive() {
        socket?.receive { [weak self] result in
            Task { @MainActor in
                switch result {
                case .success:
                    if self?.state == .waitingForApproval { self?.state = .connected }
                    self?.receive()
                case .failure:
                    self?.state = .disconnected
                }
            }
        }
    }

    private static func television(from result: NWBrowser.Result) -> SamsungTV? {
        guard case let .service(name, _, _, _) = result.endpoint else { return nil }
        return SamsungTV(id: name, name: name, host: name)
    }
}

extension RemoteStore: URLSessionWebSocketDelegate, URLSessionDelegate {
    nonisolated func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) {
        Task { @MainActor in self.state = .connected }
    }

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
