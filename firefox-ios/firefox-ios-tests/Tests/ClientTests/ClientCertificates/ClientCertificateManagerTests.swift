// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import XCTest

@testable import Client

@MainActor
final class ClientCertificateManagerTests: XCTestCase {
    private var store: MockClientCertificateStore!
    private var resetter: MockClientCertificateConnectionResetter!
    private var prompt: MockClientCertificatePrompt!
    private var isAvailable = true
    private let origin = ClientCertificateOrigin(host: "example.com", port: 443)

    override func setUp() async throws {
        try await super.setUp()
        store = MockClientCertificateStore()
        resetter = MockClientCertificateConnectionResetter()
        prompt = MockClientCertificatePrompt()
        isAvailable = true
    }

    override func tearDown() async throws {
        store = nil
        resetter = nil
        prompt = nil
        try await super.tearDown()
    }

    // MARK: - Compatibility

    func testResponse_whenFeatureUnavailable_isNotHandled() async {
        isAvailable = false
        let subject = createSubject()

        let response = await subject.response(to: request(), prompt: prompt.ask)

        XCTAssertEqual(response.kind, .notHandled)
        XCTAssertEqual(prompt.askedOrigins, [])
    }

    func testResponse_withoutImportedCertificate_isNotHandled() async {
        store.storedCertificates = []
        let subject = createSubject()

        let response = await subject.response(to: request(), prompt: prompt.ask)

        XCTAssertEqual(response.kind, .notHandled)
        XCTAssertEqual(prompt.askedOrigins, [])
    }

    // MARK: - Eligibility

    func testResponse_inPrivateTab_neverPromptsNorSends() async {
        let subject = createSubject()

        let response = await subject.response(to: request(isPrivate: true), prompt: prompt.ask)

        XCTAssertEqual(response.kind, .notSent)
        XCTAssertEqual(prompt.askedOrigins, [])
    }

    func testResponse_inPrivateTab_doesNotReuseNormalTabChoice() async {
        let subject = createSubject()
        _ = await subject.response(to: request(), prompt: prompt.ask)

        let response = await subject.response(to: request(isPrivate: true), prompt: prompt.ask)

        XCTAssertEqual(response.kind, .notSent)
    }

    func testResponse_forThirdPartyOrigin_neverSendsEvenIfAllowedElsewhere() async {
        let subject = createSubject()
        _ = await subject.response(to: request(), prompt: prompt.ask)
        let otherPage = ClientCertificateOrigin(host: "other.example.com", port: 443)

        let response = await subject.response(to: request(mainFrameOrigin: otherPage), prompt: prompt.ask)

        XCTAssertEqual(response.kind, .notSent)
        XCTAssertEqual(prompt.askedOrigins, [origin])
    }

    func testResponse_whenPortDiffersFromMainFrame_doesNotSend() async {
        let subject = createSubject()
        let mainFrame = ClientCertificateOrigin(host: "example.com", port: 8443)

        let response = await subject.response(to: request(mainFrameOrigin: mainFrame), prompt: prompt.ask)

        XCTAssertEqual(response.kind, .notSent)
        XCTAssertEqual(prompt.askedOrigins, [])
    }

    func testResponse_withoutMainFrameOrigin_doesNotSend() async {
        let subject = createSubject()
        let request = ClientCertificateRequest(origin: origin,
                                               mainFrameOrigin: nil,
                                               isPrivate: false,
                                               isInSelectedTab: true)

        let response = await subject.response(to: request, prompt: prompt.ask)

        XCTAssertEqual(response.kind, .notSent)
        XCTAssertEqual(prompt.askedOrigins, [])
    }

    func testResponse_inBackgroundTab_doesNotPromptNorRememberRefusal() async {
        let subject = createSubject()

        let background = await subject.response(to: request(isInSelectedTab: false), prompt: prompt.ask)
        let selected = await subject.response(to: request(), prompt: prompt.ask)

        XCTAssertEqual(background.kind, .notSent)
        XCTAssertEqual(selected.kind, .send)
        XCTAssertEqual(prompt.askedOrigins, [origin])
    }

    func testResponse_inBackgroundTab_reusesEarlierChoice() async {
        let subject = createSubject()
        _ = await subject.response(to: request(), prompt: prompt.ask)

        let response = await subject.response(to: request(isInSelectedTab: false), prompt: prompt.ask)

        XCTAssertEqual(response.kind, .send)
    }

    // MARK: - Choices

    func testResponse_whenUserChoosesCertificate_sendsItAndAsksOnlyOnce() async {
        let subject = createSubject()

        let first = await subject.response(to: request(), prompt: prompt.ask)
        let second = await subject.response(to: request(), prompt: prompt.ask)

        XCTAssertEqual(first.kind, .send)
        XCTAssertEqual(second.kind, .send)
        XCTAssertEqual(prompt.askedOrigins, [origin])
        XCTAssertEqual(store.requestedCredentialIDs, ["first", "first"])
    }

    func testResponse_withOneCertificate_stillAsks() async {
        let subject = createSubject()

        _ = await subject.response(to: request(), prompt: prompt.ask)

        XCTAssertEqual(prompt.askedOrigins, [origin])
    }

    func testResponse_whenUserDeclines_remembersRefusal() async {
        prompt.answer = .decline
        let subject = createSubject()

        let first = await subject.response(to: request(), prompt: prompt.ask)
        let second = await subject.response(to: request(), prompt: prompt.ask)

        XCTAssertEqual(first.kind, .notSent)
        XCTAssertEqual(second.kind, .notSent)
        XCTAssertEqual(prompt.askedOrigins, [origin])
        XCTAssertFalse(subject.hasAllowedOrigins)
    }

    func testResponse_whenPromptIsDismissed_asksAgain() async {
        prompt.answer = nil
        let subject = createSubject()

        _ = await subject.response(to: request(), prompt: prompt.ask)
        _ = await subject.response(to: request(), prompt: prompt.ask)

        XCTAssertEqual(prompt.askedOrigins, [origin, origin])
        XCTAssertFalse(subject.hasChoices)
    }

    func testResponse_choiceIsScopedToOrigin() async {
        let subject = createSubject()
        let other = ClientCertificateOrigin(host: "other.example.com", port: 443)

        _ = await subject.response(to: request(), prompt: prompt.ask)
        _ = await subject.response(to: request(origin: other, mainFrameOrigin: other), prompt: prompt.ask)

        XCTAssertEqual(prompt.askedOrigins, [origin, other])
    }

    func testResponse_whenChosenCertificateDisappeared_doesNotSendAndForgetsChoice() async {
        let subject = createSubject()
        _ = await subject.response(to: request(), prompt: prompt.ask)
        store.storedCertificates = [.mock(id: "second")]

        let response = await subject.response(to: request(), prompt: prompt.ask)

        XCTAssertEqual(response.kind, .notSent)
        XCTAssertFalse(subject.hasChoices)
    }

    func testResponse_withConcurrentChallenges_promptsOnce() async {
        prompt.holdsAnswers = true
        let subject = createSubject()

        let tasks = (0..<5).map { _ in
            Task { @MainActor in
                await subject.response(to: self.request(), prompt: self.prompt.ask).kind
            }
        }
        await prompt.waitUntilAsked()
        for _ in 0..<20 { await Task.yield() }
        prompt.release()
        var kinds = [ResponseKind]()
        for task in tasks {
            kinds.append(await task.value)
        }

        XCTAssertEqual(kinds, Array(repeating: .send, count: 5))
        XCTAssertEqual(prompt.askedOrigins, [origin])
    }

    func testResponse_whenChoicesAreForgottenDuringPrompt_discardsAnswer() async {
        prompt.holdsAnswers = true
        let subject = createSubject()

        let task = Task { @MainActor in
            await subject.response(to: self.request(), prompt: self.prompt.ask).kind
        }
        await prompt.waitUntilAsked()
        await subject.forgetAllChoices()
        prompt.release()
        let kind = await task.value

        XCTAssertEqual(kind, .notSent)
        XCTAssertFalse(subject.hasChoices)
    }

    // MARK: - Requests outside web views

    func testAllowedCredential_withoutEarlierChoice_returnsNil() {
        let subject = createSubject()

        XCTAssertNil(subject.allowedCredential(for: origin))
    }

    func testAllowedCredential_afterUserAllowedOrigin_returnsCredentialForThatOriginOnly() async {
        let subject = createSubject()
        _ = await subject.response(to: request(), prompt: prompt.ask)

        XCTAssertNotNil(subject.allowedCredential(for: origin))
        XCTAssertNil(subject.allowedCredential(for: ClientCertificateOrigin(host: "example.com", port: 8443)))
    }

    func testAllowedCredential_whenFeatureTurnedOff_returnsNil() async {
        let subject = createSubject()
        _ = await subject.response(to: request(), prompt: prompt.ask)
        isAvailable = false

        XCTAssertNil(subject.allowedCredential(for: origin))
    }

    // MARK: - Removal

    func testRemove_deletesCertificateForgetsChoicesAndResetsConnections() async throws {
        let subject = createSubject()
        _ = await subject.response(to: request(), prompt: prompt.ask)

        try await subject.remove(certificateID: "first")

        XCTAssertEqual(store.deletedIDs, ["first"])
        XCTAssertFalse(subject.hasChoices)
        XCTAssertEqual(resetter.resetCount, 1)
    }

    func testRemove_whenDeletionFails_throws() async {
        store.deleteError = .keychain(-1)
        let subject = createSubject()

        do {
            try await subject.remove(certificateID: "first")
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? ClientCertificateError, .keychain(-1))
        }
    }

    func testForgetAllChoices_resetsConnectionsAndAsksAgain() async {
        let subject = createSubject()
        _ = await subject.response(to: request(), prompt: prompt.ask)

        await subject.forgetAllChoices()
        _ = await subject.response(to: request(), prompt: prompt.ask)

        XCTAssertEqual(resetter.resetCount, 1)
        XCTAssertEqual(prompt.askedOrigins, [origin, origin])
    }

    // MARK: - Helpers

    private func createSubject() -> ClientCertificateManager {
        return ClientCertificateManager(store: store,
                                        connectionResetter: resetter,
                                        isFeatureAvailable: { [unowned self] in
            MainActor.assumeIsolated { self.isAvailable }
        })
    }

    private func request(origin: ClientCertificateOrigin? = nil,
                         mainFrameOrigin: ClientCertificateOrigin? = nil,
                         isPrivate: Bool = false,
                         isInSelectedTab: Bool = true) -> ClientCertificateRequest {
        let origin = origin ?? self.origin
        return ClientCertificateRequest(origin: origin,
                                        mainFrameOrigin: mainFrameOrigin ?? origin,
                                        isPrivate: isPrivate,
                                        isInSelectedTab: isInSelectedTab)
    }
}

private enum ResponseKind: Equatable {
    case notHandled, notSent, send
}

private extension ClientCertificateResponse {
    var kind: ResponseKind {
        switch self {
        case .notHandled: return .notHandled
        case .notSent: return .notSent
        case .send: return .send
        }
    }
}
