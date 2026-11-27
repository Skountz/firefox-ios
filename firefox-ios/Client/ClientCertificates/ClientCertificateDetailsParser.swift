// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Foundation
import X509

struct DefaultClientCertificateDetailsParser: ClientCertificateDetailsParsing {
    private let decoder: CertificateDecoding

    init(decoder: CertificateDecoding = DefaultCertificateDecoder()) {
        self.decoder = decoder
    }

    func details(fromDER data: Data) -> ClientCertificateDetails {
        guard let certificate = try? decoder.decodeCertificate(from: data) else {
            return ClientCertificateDetails(issuer: nil, expirationDate: nil)
        }
        return ClientCertificateDetails(
            issuer: String(describing: certificate.issuer),
            expirationDate: certificate.notValidAfter
        )
    }
}
