// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation
import Shared

@MainActor
final class ClientCertificateSettingsViewModel {
    private let manager: ClientCertificateManager
    private let fileManager: FileManager
    private(set) var certificates = [ClientCertificate]()

    init(manager: ClientCertificateManager, fileManager: FileManager = .default) {
        self.manager = manager
        self.fileManager = fileManager
        reload()
    }

    var canForgetChoices: Bool {
        return manager.hasChoices
    }

    func reload() {
        certificates = manager.certificates()
    }

    /// Reads the copy made by the document picker and deletes it right away, so the file with the
    /// private key doesn't stay in the app's folders.
    func consumeFile(at url: URL) throws -> Data {
        defer { try? fileManager.removeItem(at: url) }
        do {
            return try Data(contentsOf: url)
        } catch {
            throw ClientCertificateError.unreadableFile
        }
    }

    func read(pkcs12 data: Data, password: String) throws -> PendingClientCertificate {
        return try manager.read(pkcs12: data, password: password)
    }

    func add(_ pending: PendingClientCertificate) throws {
        try manager.add(pending)
        reload()
    }

    func remove(_ certificate: ClientCertificate) async throws {
        try await manager.remove(certificateID: certificate.id)
        reload()
    }

    func forgetChoices() async {
        await manager.forgetAllChoices()
    }

    static func message(for error: Error) -> String {
        switch error as? ClientCertificateError {
        case .wrongPasswordOrDamagedFile: return .ClientCertificates.Error.WrongPassword
        case .unreadableFile: return .ClientCertificates.Error.UnreadableFile
        case .noIdentity: return .ClientCertificates.Error.NoIdentity
        case .multipleIdentities: return .ClientCertificates.Error.MultipleIdentities
        case .alreadyImported: return .ClientCertificates.Error.AlreadyImported
        case .keychain, .none: return .ClientCertificates.Error.Keychain
        }
    }
}
