// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation

@testable import Client

final class MockClientCertificateStore: ClientCertificateStore {
    var storedCertificates: [ClientCertificate] = [.mock(id: "first")]
    var deleteError: ClientCertificateError?
    private(set) var requestedCredentialIDs = [String]()
    private(set) var deletedIDs = [String]()

    func certificates() -> [ClientCertificate] {
        return storedCertificates
    }

    func credential(for id: String) -> URLCredential? {
        requestedCredentialIDs.append(id)
        guard storedCertificates.contains(where: { $0.id == id }) else { return nil }
        return URLCredential(user: id, password: "", persistence: .none)
    }

    func read(pkcs12 data: Data, password: String) throws -> PendingClientCertificate {
        throw ClientCertificateError.unreadableFile
    }

    func add(_ pending: PendingClientCertificate) throws {
        storedCertificates.append(pending.certificate)
    }

    func delete(id: String) throws {
        if let deleteError { throw deleteError }
        deletedIDs.append(id)
        storedCertificates.removeAll { $0.id == id }
    }
}

@MainActor
final class MockClientCertificateConnectionResetter: ClientCertificateConnectionResetting {
    private(set) var resetCount = 0

    func resetConnections() async {
        resetCount += 1
    }
}

@MainActor
final class MockClientCertificatePrompt {
    var answer: ClientCertificateChoice? = .send(certificateID: "first")
    var holdsAnswers = false
    private(set) var askedOrigins = [ClientCertificateOrigin]()
    private var heldContinuations = [CheckedContinuation<Void, Never>]()

    func ask(origin: ClientCertificateOrigin, certificates: [ClientCertificate]) async -> ClientCertificateChoice? {
        askedOrigins.append(origin)
        if holdsAnswers {
            await withCheckedContinuation { heldContinuations.append($0) }
        }
        return answer
    }

    func waitUntilAsked() async {
        while heldContinuations.isEmpty {
            await Task.yield()
        }
    }

    func release() {
        holdsAnswers = false
        let continuations = heldContinuations
        heldContinuations = []
        continuations.forEach { $0.resume() }
    }
}

extension ClientCertificate {
    static func mock(id: String,
                     subject: String = "Test Client",
                     expirationDate: Date? = nil) -> ClientCertificate {
        return ClientCertificate(id: id, subject: subject, issuer: "CN=Test CA", expirationDate: expirationDate)
    }
}
