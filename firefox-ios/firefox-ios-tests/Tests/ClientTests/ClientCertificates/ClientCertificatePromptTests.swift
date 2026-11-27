// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Shared
import XCTest

@testable import Client

@MainActor
final class ClientCertificatePromptTests: XCTestCase {
    private final class Answers: @unchecked Sendable {
        var received = [ClientCertificateChoice?]()
    }

    func testAnswer_isDeliveredOnlyOnce() {
        let answers = Answers()
        var subject: ClientCertificatePromptAnswer? = ClientCertificatePromptAnswer { answers.received.append($0) }

        subject?.resolve(.decline)
        subject?.resolve(.send(certificateID: "first"))
        subject = nil

        XCTAssertEqual(answers.received, [.decline])
    }

    func testAnswer_whenDiscardedWithoutTap_reportsNoAnswer() {
        let answers = Answers()
        var subject: ClientCertificatePromptAnswer? = ClientCertificatePromptAnswer { answers.received.append($0) }
        XCTAssertNotNil(subject)

        subject = nil

        XCTAssertEqual(answers.received, [nil])
    }

    func testWaitUntil_waitsForPresenterToBeFree() async {
        var pauses = 0

        let result = await ClientCertificatePrompt.waitUntil({ pauses == 3 },
                                                             while: { true },
                                                             attempts: 10,
                                                             pause: { pauses += 1 })

        XCTAssertTrue(result)
        XCTAssertEqual(pauses, 3)
    }

    func testWaitUntil_stopsWhenNoLongerWanted() async {
        var pauses = 0

        let result = await ClientCertificatePrompt.waitUntil({ false },
                                                             while: { pauses < 2 },
                                                             attempts: 10,
                                                             pause: { pauses += 1 })

        XCTAssertFalse(result)
        XCTAssertEqual(pauses, 2)
    }

    func testWaitUntil_givesUpAfterAllAttempts() async {
        var pauses = 0

        let result = await ClientCertificatePrompt.waitUntil({ false },
                                                             while: { true },
                                                             attempts: 4,
                                                             pause: { pauses += 1 })

        XCTAssertFalse(result)
        XCTAssertEqual(pauses, 4)
    }

    func testRetryURL_forErrorPageOfSameOrigin_returnsFailedPage() {
        let url = ClientCertificatePromptTests.errorPage(for: "https://example.com/page")

        let result = BrowserViewController.clientCertificateRetryURL(
            currentURL: url,
            origin: ClientCertificateOrigin(host: "example.com", port: 443)
        )

        XCTAssertEqual(result?.absoluteString, "https://example.com/page")
    }

    func testRetryURL_forAnotherOriginOrOrdinaryPage_returnsNil() {
        let origin = ClientCertificateOrigin(host: "example.com", port: 443)

        XCTAssertNil(BrowserViewController.clientCertificateRetryURL(
            currentURL: ClientCertificatePromptTests.errorPage(for: "https://other.example.com/"),
            origin: origin
        ))
        XCTAssertNil(BrowserViewController.clientCertificateRetryURL(
            currentURL: URL(string: "https://example.com/page"),
            origin: origin
        ))
        XCTAssertNil(BrowserViewController.clientCertificateRetryURL(currentURL: nil, origin: origin))
    }

    private static func errorPage(for url: String) -> URL? {
        var components = URLComponents(string: "\(InternalURL.baseUrl)/\(ErrorPageHandler.path)")
        components?.queryItems = [URLQueryItem(name: InternalURL.Param.url.rawValue, value: url)]
        return components?.url
    }
}
