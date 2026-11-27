// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import XCTest

@testable import Client

@MainActor
final class ClientCertificateDownloadAuthenticatorTests: XCTestCase {
    private var store: MockClientCertificateStore!
    private var prompt: MockClientCertificatePrompt!
    private let origin = ClientCertificateOrigin(host: "example.com", port: 443)

    override func setUp() async throws {
        try await super.setUp()
        store = MockClientCertificateStore()
        prompt = MockClientCertificatePrompt()
    }

    override func tearDown() async throws {
        store = nil
        prompt = nil
        try await super.tearDown()
    }

    func testDownloadAuthenticator_withoutAllowedOrigin_isNil() {
        XCTAssertNil(createManager().downloadAuthenticator(isPrivate: false))
    }

    func testDownloadAuthenticator_afterRefusal_isNil() async {
        prompt.answer = .decline
        let manager = await createManagerAfterPrompt()

        XCTAssertNil(manager.downloadAuthenticator(isPrivate: false))
    }

    func testDownloadAuthenticator_forPrivateTab_isNil() async {
        let manager = await createManagerAfterPrompt()

        XCTAssertNil(manager.downloadAuthenticator(isPrivate: true))
        XCTAssertNotNil(manager.downloadAuthenticator(isPrivate: false))
    }

    func testRespond_forAllowedOrigin_usesCredential() async {
        let manager = await createManagerAfterPrompt()

        let result = await respond(manager, host: "example.com", method: NSURLAuthenticationMethodClientCertificate)

        XCTAssertEqual(result?.disposition, .useCredential)
        XCTAssertEqual(result?.hasCredential, true)
    }

    func testRespond_forAnotherOrigin_usesDefaultHandling() async {
        let manager = await createManagerAfterPrompt()

        let result = await respond(manager,
                                   host: "other.example.com",
                                   method: NSURLAuthenticationMethodClientCertificate)

        XCTAssertEqual(result?.disposition, .performDefaultHandling)
        XCTAssertEqual(result?.hasCredential, false)
    }

    func testRespond_forOtherChallenge_leavesItToCaller() async {
        let manager = await createManagerAfterPrompt()
        let authenticator = manager.downloadAuthenticator(isPrivate: false)

        let handled = authenticator?.respond(
            to: challenge(host: "example.com", method: NSURLAuthenticationMethodHTTPBasic)
        ) { _, _ in XCTFail("Must not be called") }

        XCTAssertEqual(handled, false)
    }

    private struct Result: Sendable {
        let disposition: URLSession.AuthChallengeDisposition
        let hasCredential: Bool
    }

    private func respond(_ manager: ClientCertificateManager, host: String, method: String) async -> Result? {
        guard let authenticator = manager.downloadAuthenticator(isPrivate: false) else { return nil }
        let challenge = challenge(host: host, method: method)
        return await withCheckedContinuation { continuation in
            let handled = authenticator.respond(to: challenge) { disposition, credential in
                continuation.resume(returning: Result(disposition: disposition, hasCredential: credential != nil))
            }
            if !handled {
                continuation.resume(returning: nil)
            }
        }
    }

    private func createManager() -> ClientCertificateManager {
        return ClientCertificateManager(store: store,
                                        connectionResetter: MockClientCertificateConnectionResetter(),
                                        isFeatureAvailable: { true })
    }

    private func createManagerAfterPrompt() async -> ClientCertificateManager {
        let manager = createManager()
        _ = await manager.response(to: ClientCertificateRequest(origin: origin,
                                                                mainFrameOrigin: origin,
                                                                isPrivate: false,
                                                                isInSelectedTab: true),
                                   prompt: prompt.ask)
        return manager
    }

    private func challenge(host: String, method: String) -> URLAuthenticationChallenge {
        let space = URLProtectionSpace(host: host,
                                       port: 443,
                                       protocol: "https",
                                       realm: nil,
                                       authenticationMethod: method)
        return URLAuthenticationChallenge(protectionSpace: space,
                                          proposedCredential: nil,
                                          previousFailureCount: 0,
                                          failureResponse: nil,
                                          error: nil,
                                          sender: MockClientCertificateChallengeSender())
    }
}

private final class MockClientCertificateChallengeSender: NSObject, URLAuthenticationChallengeSender {
    func use(_ credential: URLCredential, for challenge: URLAuthenticationChallenge) {}
    func continueWithoutCredential(for challenge: URLAuthenticationChallenge) {}
    func cancel(_ challenge: URLAuthenticationChallenge) {}
}
