// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import XCTest

@testable import Client

final class ClientCertificateOriginTests: XCTestCase {
    private let sentMessage = "sent"
    private let notSentMessage = "not sent"

    func testInit_withHTTPSURL_usesDefaultPort() {
        let origin = ClientCertificateOrigin(url: URL(string: "https://Example.com/path?query"))

        XCTAssertEqual(origin, ClientCertificateOrigin(host: "example.com", port: 443))
        XCTAssertEqual(origin?.displayName, "example.com")
    }

    func testInit_withCustomPort_showsPort() {
        let origin = ClientCertificateOrigin(url: URL(string: "https://example.com:8443/"))

        XCTAssertEqual(origin?.displayName, "example.com:8443")
    }

    func testInit_withNonHTTPSURL_returnsNil() {
        XCTAssertNil(ClientCertificateOrigin(url: URL(string: "http://example.com")))
        XCTAssertNil(ClientCertificateOrigin(url: URL(string: "about:blank")))
        XCTAssertNil(ClientCertificateOrigin(url: URL(string: "internal://local/errorpage")))
        XCTAssertNil(ClientCertificateOrigin(url: nil))
    }

    func testIsExpired() {
        let now = Date()

        XCTAssertTrue(ClientCertificate.mock(id: "a", expirationDate: now - 1).isExpired(at: now))
        XCTAssertFalse(ClientCertificate.mock(id: "b", expirationDate: now + 1).isExpired(at: now))
        XCTAssertFalse(ClientCertificate.mock(id: "c").isExpired(at: now))
    }

    func testExplain_forErrorCodesSeenWithClientCertificates_replacesDescription() {
        let codes = [NSURLErrorNetworkConnectionLost,
                     NSURLErrorSecureConnectionFailed,
                     NSURLErrorClientCertificateRejected,
                     NSURLErrorClientCertificateRequired]

        for code in codes {
            let explained = explain(code: code, didSendCertificate: false)

            XCTAssertEqual(explained?.localizedDescription, notSentMessage, "code \(code)")
            XCTAssertEqual(explained?.code, code)
        }
    }

    func testExplain_whenCertificateWasSent_usesSentMessage() {
        let explained = explain(code: NSURLErrorClientCertificateRejected, didSendCertificate: true)

        XCTAssertEqual(explained?.localizedDescription, sentMessage)
    }

    func testExplain_forUnrelatedError_returnsNil() {
        XCTAssertNil(explain(code: NSURLErrorNotConnectedToInternet, didSendCertificate: false))
        XCTAssertNil(explain(code: NSURLErrorCancelled, didSendCertificate: false))
        XCTAssertNil(explain(code: NSURLErrorServerCertificateUntrusted, didSendCertificate: false))
    }

    func testExplain_forAnotherOrigin_returnsNil() {
        XCTAssertNil(explain(code: NSURLErrorNetworkConnectionLost,
                             didSendCertificate: false,
                             failingURL: "https://other.example.com"))
    }

    private func explain(code: Int,
                         didSendCertificate: Bool,
                         failingURL: String = "https://example.com/page") -> NSError? {
        let attempt = ClientCertificateNavigationAttempt(
            origin: ClientCertificateOrigin(host: "example.com", port: 443),
            didSendCertificate: didSendCertificate
        )
        return attempt.explain(NSError(domain: NSURLErrorDomain, code: code),
                               failingURL: URL(string: failingURL)!,
                               certificateSentMessage: sentMessage,
                               notSentMessage: notSentMessage)
    }
}
