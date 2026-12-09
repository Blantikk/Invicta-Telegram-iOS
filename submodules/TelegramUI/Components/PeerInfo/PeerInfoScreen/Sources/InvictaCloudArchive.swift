import Foundation
import AccountContext
import SwiftSignalKit
import TelegramCore

enum InvictaCloudArchiveError: Error {
    case authorisation
    case unavailable
    case noArchive
    case invalidArchive
}

private final class InvictaCloudRedirectBlocker: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum InvictaCloudArchive {
    private struct Response: Decodable {
        let owner: Int64
        let archive: String?
    }

    @MainActor
    static func fetch(context: AccountContext) async throws -> InvictaAndroidProfile {
        let origin = URL(string: "https://invicta-premium.vists3445.workers.dev")!
        let resolve = context.engine.peers.resolvePeerByName(name: "InvictaGramRu_bot", referrer: nil)
        |> mapToSignal { result -> Signal<EnginePeer?, NoError> in
            if case let .result(peer) = result {
                return .single(peer)
            }
            return .complete()
        }
        let peer = try await self.first(resolve)
        guard case let .user(bot)? = peer, bot.botInfo != nil else {
            throw InvictaCloudArchiveError.authorisation
        }
        let webView = try await self.first(context.engine.messages.requestMainWebView(peerId: bot.id, botId: bot.id, source: .generic, themeParams: nil, compact: false, fullscreen: false))
        guard let launch = URLComponents(string: webView.url), launch.scheme == origin.scheme,
              launch.host == origin.host, launch.port == nil, launch.path == "/mini-app" else {
            throw InvictaCloudArchiveError.authorisation
        }
        var fragment = URLComponents()
        fragment.percentEncodedQuery = launch.percentEncodedFragment
        guard let initData = fragment.queryItems?.first(where: { $0.name == "tgWebAppData" })?.value,
              !initData.isEmpty else {
            throw InvictaCloudArchiveError.authorisation
        }
        try Task.checkCancellation()
        var request = URLRequest(url: origin.appendingPathComponent("v1/me/chimera-archive"))
        request.timeoutInterval = 15
        request.setValue(initData, forHTTPHeaderField: "X-Telegram-Init-Data")
        let session = URLSession(configuration: .ephemeral, delegate: InvictaCloudRedirectBlocker(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (body, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else {
            throw InvictaCloudArchiveError.unavailable
        }
        guard response.statusCode != 401 && response.statusCode != 403 else {
            throw InvictaCloudArchiveError.authorisation
        }
        guard response.statusCode == 200 else {
            throw InvictaCloudArchiveError.unavailable
        }
        guard body.count <= 256 * 1024, let envelope = try? JSONDecoder().decode(Response.self, from: body),
              envelope.owner == context.account.peerId.id._internalGetInt64Value() else {
            throw InvictaCloudArchiveError.invalidArchive
        }
        guard let archive = envelope.archive else {
            throw InvictaCloudArchiveError.noArchive
        }
        guard let profile = InvictaAndroidProfile.parse(archive) else {
            throw InvictaCloudArchiveError.invalidArchive
        }
        return profile
    }

    private static func first<Value, Failure>(_ signal: Signal<Value, Failure>) async throws -> Value {
        let result = signal
        |> mapError { _ in InvictaCloudArchiveError.authorisation }
        |> timeout(12, queue: .mainQueue(), alternate: .fail(.unavailable))
        |> take(1)
        return try await withCheckedThrowingContinuation { continuation in
            let finished = Atomic(value: false)
            let _ = result.startStandalone(next: { value in
                if !finished.swap(true) {
                    continuation.resume(returning: value)
                }
            }, error: { error in
                if !finished.swap(true) {
                    continuation.resume(throwing: error)
                }
            }, completed: {
                if !finished.swap(true) {
                    continuation.resume(throwing: InvictaCloudArchiveError.authorisation)
                }
            })
        }
    }
}
