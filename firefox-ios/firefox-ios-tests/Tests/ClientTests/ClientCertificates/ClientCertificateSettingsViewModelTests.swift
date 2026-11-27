// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import XCTest

@testable import Client

@MainActor
final class ClientCertificateSettingsViewModelTests: XCTestCase {
    private var store: MockClientCertificateStore!
    private var resetter: MockClientCertificateConnectionResetter!

    override func setUp() async throws {
        try await super.setUp()
        store = MockClientCertificateStore()
        resetter = MockClientCertificateConnectionResetter()
    }

    override func tearDown() async throws {
        store = nil
        resetter = nil
        try await super.tearDown()
    }

    func testConsumeFile_returnsContentsAndDeletesFile() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".p12")
        try Data("contents".utf8).write(to: url)

        let data = try createSubject().consumeFile(at: url)

        XCTAssertEqual(data, Data("contents".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testConsumeFile_whenMissing_throwsUnreadable() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

        XCTAssertThrowsError(try createSubject().consumeFile(at: url)) { error in
            XCTAssertEqual(error as? ClientCertificateError, .unreadableFile)
        }
    }

    func testRemove_updatesListAndResetsConnections() async throws {
        let subject = createSubject()

        try await subject.remove(subject.certificates[0])

        XCTAssertTrue(subject.certificates.isEmpty)
        XCTAssertEqual(resetter.resetCount, 1)
    }

    func testMessage_isDistinctForEachImportError() {
        let errors: [ClientCertificateError] = [.wrongPasswordOrDamagedFile,
                                                .unreadableFile,
                                                .noIdentity,
                                                .multipleIdentities,
                                                .alreadyImported,
                                                .keychain(-1)]

        let messages = errors.map { ClientCertificateSettingsViewModel.message(for: $0) }

        XCTAssertEqual(Set(messages).count, errors.count)
    }

    func testDetails_marksExpiredCertificate() {
        let now = Date()
        let expired = ClientCertificate.mock(id: "a", expirationDate: now - 86_400)
        let valid = ClientCertificate.mock(id: "b", expirationDate: now + 86_400)
        XCTAssertTrue(expired.displayDetails(at: now).contains("Expired "))
        XCTAssertTrue(valid.displayDetails(at: now).contains("Expires "))
        XCTAssertEqual(expired.displayTitle(at: now), "Test Client (expired)")
        XCTAssertEqual(valid.displayTitle(at: now), "Test Client")
    }

    private func createSubject() -> ClientCertificateSettingsViewModel {
        let manager = ClientCertificateManager(store: store,
                                               connectionResetter: resetter,
                                               isFeatureAvailable: { true })
        return ClientCertificateSettingsViewModel(manager: manager)
    }
}
