// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Common
import XCTest

@testable import Client

@MainActor
final class ClientCertificatePickerViewControllerTests: XCTestCase {
    private final class Answers: @unchecked Sendable {
        var received = [ClientCertificateChoice?]()
    }

    private var answers: Answers!

    override func setUp() async throws {
        try await super.setUp()
        await DependencyHelperMock().bootstrapDependencies()
        answers = Answers()
    }

    override func tearDown() async throws {
        answers = nil
        DependencyHelperMock().reset()
        try await super.tearDown()
    }

    func testList_hasOneRowPerCertificate_evenWithMany() {
        let subject = createSubject(certificates: (1...25).map { .mock(id: "\($0)", subject: "Name \($0)") })

        XCTAssertEqual(subject.tableView(subject.tableView, numberOfRowsInSection: 0), 25)
    }

    func testRow_tellsApartCertificatesSharingAName() {
        let subject = createSubject(certificates: [
            .mock(id: "old", expirationDate: Date.distantPast),
            .mock(id: "new", expirationDate: Date.distantFuture)
        ])

        let old = content(of: subject, row: 0)
        let new = content(of: subject, row: 1)

        XCTAssertEqual(old?.text, "Test Client (expired)")
        XCTAssertEqual(new?.text, "Test Client")
        XCTAssertEqual(new?.secondaryText?.contains("CN=Test CA"), true)
        XCTAssertNotEqual(old?.secondaryText, new?.secondaryText)
    }

    func testSelectingRow_sendsThatCertificateOnce() {
        let subject = createSubject(certificates: [.mock(id: "first"), .mock(id: "second")])

        subject.tableView(subject.tableView, didSelectRowAt: IndexPath(row: 1, section: 0))
        subject.tableView(subject.tableView, didSelectRowAt: IndexPath(row: 0, section: 0))

        XCTAssertEqual(answers.received, [.send(certificateID: "second")])
    }

    func testDontSendButton_declines() throws {
        let subject = createSubject(certificates: [.mock(id: "first")])
        let button = try XCTUnwrap(subject.toolbarItems?.first { $0.action != nil })

        _ = subject.perform(try XCTUnwrap(button.action))

        XCTAssertEqual(answers.received, [.decline])
    }

    func testDiscardedPicker_reportsNoAnswer() {
        var subject: ClientCertificatePickerViewController? = createSubject(certificates: [.mock(id: "first")])
        XCTAssertNotNil(subject)

        subject = nil

        XCTAssertEqual(answers.received, [nil])
    }

    func testPresentation_cannotBeSwipedAway() {
        let subject = createSubject(certificates: [.mock(id: "first")])

        XCTAssertTrue(subject.embeddedForPresentation().isModalInPresentation)
    }

    private func createSubject(certificates: [ClientCertificate]) -> ClientCertificatePickerViewController {
        let answers: Answers = answers
        let subject = ClientCertificatePickerViewController(
            windowUUID: .XCTestDefaultUUID,
            origin: ClientCertificateOrigin(host: "example.com", port: 443),
            certificates: certificates,
            answer: ClientCertificatePromptAnswer { answers.received.append($0) }
        )
        subject.loadViewIfNeeded()
        return subject
    }

    private func content(of subject: ClientCertificatePickerViewController, row: Int) -> UIListContentConfiguration? {
        let cell = subject.tableView(subject.tableView, cellForRowAt: IndexPath(row: row, section: 0))
        return cell.contentConfiguration as? UIListContentConfiguration
    }
}
