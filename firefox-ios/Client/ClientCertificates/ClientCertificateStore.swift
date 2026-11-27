// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import CryptoKit
import Foundation
import Security

enum ClientCertificateError: Error, Equatable {
    case wrongPasswordOrDamagedFile
    case unreadableFile
    case noIdentity
    case multipleIdentities
    case alreadyImported
    case keychain(OSStatus)
}

/// An identity read from a PKCS #12 file which is not stored yet, so the user can confirm it first.
struct PendingClientCertificate {
    let certificate: ClientCertificate
    let identity: SecIdentity
}

protocol ClientCertificateStore {
    func certificates() -> [ClientCertificate]
    func credential(for id: String) -> URLCredential?
    func read(pkcs12 data: Data, password: String) throws -> PendingClientCertificate
    func add(_ pending: PendingClientCertificate) throws
    func delete(id: String) throws
}

struct ClientCertificateDetails: Equatable {
    let issuer: String?
    let expirationDate: Date?
}

protocol ClientCertificateDetailsParsing {
    func details(fromDER data: Data) -> ClientCertificateDetails
}

/// Stores identities in a keychain access group that only the app belongs to,
/// so that extensions cannot read the private keys. Items stay on this device.
struct KeychainClientCertificateStore: ClientCertificateStore {
    /// `nil` uses the default access group, which is only meant for tests.
    private let accessGroup: String?
    private let detailsParser: ClientCertificateDetailsParsing

    init(accessGroup: String?, detailsParser: ClientCertificateDetailsParsing) {
        self.accessGroup = accessGroup
        self.detailsParser = detailsParser
    }

    func certificates() -> [ClientCertificate] {
        return storedIdentities()
            .compactMap { describe($0) }
            .sorted { ($0.subject, $0.id) < ($1.subject, $1.id) }
    }

    func credential(for id: String) -> URLCredential? {
        guard let identity = identity(for: id) else { return nil }
        // The keychain is the only place the credential is kept, so removing the item is enough to revoke it.
        return URLCredential(identity: identity, certificates: nil, persistence: .none)
    }

    func read(pkcs12 data: Data, password: String) throws -> PendingClientCertificate {
        var items: CFArray?
        let options = [kSecImportExportPassphrase as String: password] as CFDictionary
        let status = SecPKCS12Import(data as CFData, options, &items)

        switch status {
        case errSecSuccess: break
        case errSecAuthFailed, errSecPkcs12VerifyFailure: throw ClientCertificateError.wrongPasswordOrDamagedFile
        default: throw ClientCertificateError.unreadableFile
        }

        let identities = (items as? [[String: Any]] ?? []).compactMap { item -> SecIdentity? in
            guard let value = item[kSecImportItemIdentity as String] else { return nil }
            // swiftlint:disable:next force_cast
            return (value as! SecIdentity)
        }
        guard let identity = identities.first else { throw ClientCertificateError.noIdentity }
        guard identities.count == 1 else { throw ClientCertificateError.multipleIdentities }
        guard let certificate = describe(identity) else { throw ClientCertificateError.unreadableFile }

        return PendingClientCertificate(certificate: certificate, identity: identity)
    }

    func add(_ pending: PendingClientCertificate) throws {
        guard self.identity(for: pending.certificate.id) == nil else { throw ClientCertificateError.alreadyImported }

        var query = baseQuery()
        query.removeValue(forKey: kSecClass as String)
        query[kSecValueRef as String] = pending.identity
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly

        let status = SecItemAdd(query as CFDictionary, nil)
        switch status {
        case errSecSuccess: return
        case errSecDuplicateItem: throw ClientCertificateError.alreadyImported
        default: throw ClientCertificateError.keychain(status)
        }
    }

    /// Deletes a single identity, never a whole keychain class.
    func delete(id: String) throws {
        guard let identity = identity(for: id) else { return }

        var query = baseQuery()
        query[kSecValueRef as String] = identity

        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw ClientCertificateError.keychain(status)
        }
    }

    // MARK: - Private

    private func baseQuery() -> [String: Any] {
        var query: [String: Any] = [kSecClass as String: kSecClassIdentity]
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        return query
    }

    private func storedIdentities() -> [SecIdentity] {
        var query = baseQuery()
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        query[kSecReturnRef as String] = true

        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return [] }
        return result as? [SecIdentity] ?? []
    }

    private func identity(for id: String) -> SecIdentity? {
        return storedIdentities().first { identity in
            guard let data = derData(of: identity) else { return false }
            return fingerprint(of: data) == id
        }
    }

    private func derData(of identity: SecIdentity) -> Data? {
        var certificate: SecCertificate?
        guard SecIdentityCopyCertificate(identity, &certificate) == errSecSuccess, let certificate else { return nil }
        return SecCertificateCopyData(certificate) as Data
    }

    private func fingerprint(of data: Data) -> String {
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func describe(_ identity: SecIdentity) -> ClientCertificate? {
        guard let data = derData(of: identity),
              let certificate = SecCertificateCreateWithData(nil, data as CFData)
        else { return nil }

        let details = detailsParser.details(fromDER: data)
        return ClientCertificate(
            id: fingerprint(of: data),
            subject: SecCertificateCopySubjectSummary(certificate) as String? ?? "",
            issuer: details.issuer,
            expirationDate: details.expirationDate
        )
    }
}
