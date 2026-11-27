// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation

enum ClientCertificateChoice: Equatable, Sendable {
    case send(certificateID: String)
    case decline
}

struct ClientCertificateRequest {
    let origin: ClientCertificateOrigin
    let mainFrameOrigin: ClientCertificateOrigin?
    let isPrivate: Bool
    let isInSelectedTab: Bool
}

enum ClientCertificateResponse {
    /// The feature is off or no certificate was imported, so the caller must behave as if it didn't exist.
    case notHandled
    case notSent
    case send(URLCredential)
}

/// Drops the connections WebKit keeps open, which otherwise stay authenticated after a certificate is removed.
@MainActor
protocol ClientCertificateConnectionResetting {
    func resetConnections() async
}

/// Decides when a certificate may be sent. Choices are only kept in memory, so that no list of
/// visited sites is written to disk.
@MainActor
final class ClientCertificateManager {
    typealias Prompt = @MainActor (ClientCertificateOrigin, [ClientCertificate]) async -> ClientCertificateChoice?

    private let store: ClientCertificateStore
    private let connectionResetter: ClientCertificateConnectionResetting
    private let isFeatureAvailable: () -> Bool

    private var choices = [ClientCertificateOrigin: ClientCertificateChoice]()
    private var pendingPrompts = [ClientCertificateOrigin: Task<ClientCertificateChoice?, Never>]()
    /// Incremented when choices are forgotten, to discard the answers of prompts shown before that.
    private var generation = 0

    init(store: ClientCertificateStore,
         connectionResetter: ClientCertificateConnectionResetting,
         isFeatureAvailable: @escaping () -> Bool) {
        self.store = store
        self.connectionResetter = connectionResetter
        self.isFeatureAvailable = isFeatureAvailable
    }

    var isAvailable: Bool {
        return isFeatureAvailable()
    }

    var hasChoices: Bool {
        return !choices.isEmpty
    }

    var hasAllowedOrigins: Bool {
        return choices.values.contains { $0 != .decline }
    }

    // MARK: - Challenges

    /// Answers a challenge from a web view, asking the user if needed.
    func response(to request: ClientCertificateRequest, prompt: @escaping Prompt) async -> ClientCertificateResponse {
        guard isAvailable else { return .notHandled }
        let certificates = store.certificates()
        guard !certificates.isEmpty else { return .notHandled }

        // Only the site the user is visiting may use a certificate, never a third party it embeds.
        guard !request.isPrivate, request.origin == request.mainFrameOrigin else { return .notSent }

        if let choice = choices[request.origin] {
            return response(for: choice, origin: request.origin)
        }

        guard request.isInSelectedTab,
              let choice = await askOnce(origin: request.origin, certificates: certificates, prompt: prompt)
        else { return .notSent }

        return response(for: choice, origin: request.origin)
    }

    /// For requests made outside web views, such as downloads. They never prompt and can only reuse
    /// a choice the user already made.
    func allowedCredential(for origin: ClientCertificateOrigin) -> URLCredential? {
        guard isAvailable, case let .send(certificateID) = choices[origin] else { return nil }
        return store.credential(for: certificateID)
    }

    /// Asks again next time. Used when a connection failed after a certificate was sent or withheld.
    func forgetChoice(for origin: ClientCertificateOrigin) {
        choices[origin] = nil
    }

    // MARK: - Management

    func certificates() -> [ClientCertificate] {
        return store.certificates()
    }

    func read(pkcs12 data: Data, password: String) throws -> PendingClientCertificate {
        return try store.read(pkcs12: data, password: password)
    }

    func add(_ pending: PendingClientCertificate) throws {
        try store.add(pending)
    }

    func remove(certificateID: String) async throws {
        try store.delete(id: certificateID)
        await forgetAllChoices()
    }

    func forgetAllChoices() async {
        generation += 1
        choices.removeAll()
        pendingPrompts.removeAll()
        await connectionResetter.resetConnections()
    }

    // MARK: - Private

    private func response(for choice: ClientCertificateChoice,
                          origin: ClientCertificateOrigin) -> ClientCertificateResponse {
        switch choice {
        case .decline:
            return .notSent
        case let .send(certificateID):
            guard let credential = store.credential(for: certificateID) else {
                forgetChoice(for: origin)
                return .notSent
            }
            return .send(credential)
        }
    }

    /// One page load can open several connections, so concurrent challenges share a single prompt.
    private func askOnce(origin: ClientCertificateOrigin,
                         certificates: [ClientCertificate],
                         prompt: @escaping Prompt) async -> ClientCertificateChoice? {
        if let pending = pendingPrompts[origin] {
            return await pending.value
        }

        let promptGeneration = generation
        let task = Task { @MainActor () -> ClientCertificateChoice? in
            let choice = await prompt(origin, certificates)
            guard promptGeneration == self.generation else { return nil }
            self.pendingPrompts[origin] = nil
            if let choice {
                self.choices[origin] = choice
            }
            return choice
        }
        pendingPrompts[origin] = task
        return await task.value
    }
}
