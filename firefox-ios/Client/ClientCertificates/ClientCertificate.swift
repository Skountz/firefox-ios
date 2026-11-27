// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation

/// What the app shows about an imported identity. The private key never leaves the keychain.
struct ClientCertificate: Equatable, Sendable {
    /// SHA-256 fingerprint of the certificate.
    let id: String
    let subject: String
    let issuer: String?
    let expirationDate: Date?

    func isExpired(at date: Date = Date()) -> Bool {
        guard let expirationDate else { return false }
        return expirationDate < date
    }
}

/// The unit of consent: an exact HTTPS host and port.
struct ClientCertificateOrigin: Hashable, Sendable {
    private static let defaultPort = 443

    let host: String
    let port: Int

    init(host: String, port: Int) {
        self.host = host.lowercased()
        self.port = port
    }

    init?(url: URL?) {
        guard let url, url.scheme?.lowercased() == "https", let host = url.host, !host.isEmpty else { return nil }
        self.init(host: host, port: url.port ?? Self.defaultPort)
    }

    var displayName: String {
        return port == Self.defaultPort ? host : "\(host):\(port)"
    }
}
