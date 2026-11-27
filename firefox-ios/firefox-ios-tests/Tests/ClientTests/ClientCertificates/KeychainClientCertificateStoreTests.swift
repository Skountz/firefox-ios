// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import XCTest

@testable import Client

/// Uses the simulator's keychain, in the test host's default access group.
final class KeychainClientCertificateStoreTests: XCTestCase {
    private static let password = "unit-test"
    // Test-only P-256 key and self-signed certificate, valid for 100 years. Never trusted anywhere.
    // Exported with `openssl pkcs12 -export -legacy`.
    private static let identityPKCS12 = """
        MIIDigIBAzCCA0gGCSqGSIb3DQEHAaCCAzkEggM1MIIDMTCCAicGCSqGSIb3DQEHBqCCAhgwggIUAgEAMIICDQYJKoZIhvcNAQcB
        MBwGCiqGSIb3DQEMAQYwDgQIZCHd5NDAfZYCAggAgIIB4LUWv5lInN9VKEG6EFm2hIE442INc1yXxTMMXv5J1aN45D+vo8XxuNg/
        QxVAGJ+7I7ihUOUEnH518faMs2nOoQxC0EQZl88HAm/j7puW+ckFF5o8Hz8gsqMt+GYBxz3lhyE0VSLK8r39zP51FYFqmi8+rPGQ
        fJXJTwmtJuiPV5966UiZhvapHUJGHhiG7mbXbzGX3PPKOc3vzF7Z+e+DwPcnJlsq4Ev/7l/kF8eWa0QlY0uAdgCvtp1atPAe61UB
        NDkqsp0J1cWLRcuffqDNnC+1M28hyEsCJ5uPQWoPTm/M9WN+p6lt2ATT3DDcCfXT/jk/inyF6zPcR6on18yK0NwvCEtkiXWLfaWU
        NxbjDpi1F6Ft4wuMZIm39dGnJGaFtLHZsdkqcnBQ8E+fSa+WMXv33uIqvzDBI8+01uBaNZJij/kEp8TQboBm7X61SR3NMZFNyHgl
        90aSXNLH/lG1nxU5z6S1IrzlsMpsAsxwzPwSBRBsspZ176iUGrmpVnLetHD0rSCY5Cc5zKa3UR/QT85TXkiNUntQ5ZDW9HXR2C3L
        dMwJDE8TldRwmK112DQVgPr2ulshjOyyb6UEtxJ173A0fA0awf2MuUn2/g+y3r9JR0SSIoJTpia2F6IpojSYtTCCAQIGCSqGSIb3
        DQEHAaCB9ASB8TCB7jCB6wYLKoZIhvcNAQwKAQKggbQwgbEwHAYKKoZIhvcNAQwBAzAOBAgfIrPlH7XT7gICCAAEgZAOyYu9uGgh
        6MDR3HJ6jVyTd1k00zArQ0lVDt7RVw9d4IebO6xt+um63KeKf2ts7OqVVBce/RpzkKNWuBudNBlGHX4uQ4K/soKlebuM6NuzgBta
        3S3X72i3SD6QQn8E79Jo5pCkvFfPAqp5g7vLLp/yVIehqy0MHCD74Z7e7QyrsbEuul37pkxgfFe+GnbYEgExJTAjBgkqhkiG9w0B
        CRUxFgQUHnmJ7MpGRlU1VaE5G+YUmXKPck4wOTAhMAkGBSsOAwIaBQAEFGOBEZGa1oH2crOnNVNu06IHMQ5hBBDHkI5N4Iz0/gs5
        hETNWMvGAgIIAA==
        """
    private static let certificateOnlyPKCS12 = """
        MIICXAIBAzCCAhoGCSqGSIb3DQEHAaCCAgsEggIHMIICAzCCAf8GCSqGSIb3DQEHBqCCAfAwggHsAgEAMIIB5QYJKoZIhvcNAQcB
        MBwGCiqGSIb3DQEMAQYwDgQIa9U4MqQF/fICAggAgIIBuCtHzrjELYJqU1aQ1ki1qra3IG5bP2TNPz5m3ZxtLqs1WUMLf2K+5bMh
        pQhrBIaQc+mMunhJPJQHculZMna4O575TaVHJTr47ZzYZe7yKSYMOjDl3u3w3JrgfxdTPR/eAU468ApCzUpU/565Rlo+KoCM+EVq
        VaWV0oMCM2BPzWfwfaYkoXrlTPFxL0TDyOVerGXqKRs8qrShb6B9CbRTiSwBcjXwriwYV/4xbI/c2dETUkPlAd0Y9GWQY5nUT3/v
        od0gut3Hzuhw9vUPVDdmTx32aB36DG83Z61S/98rCum63no3juAQDrsK7Tb5Y742BP5busLHJaw7MLmNgUzwafkN5ZejK2guIGHC
        SYgXoxk2SfbFtcsUNlV+KYXAVTYq9GuHDVRgFHYf68h3ftEAh7yY7PiZA18MQOW0XFbPI88mcC/G6+MrSqZs8Q4hq6mmbhiR5J1/
        M3J8fHZdrARd/yKgaWlsRHkhuX48A8ytttBfymewqe/mbLnj7qWQa0YHL2aPDHv5KF+YTKu4clL75Tjg/M3C56Gn7svFX2X2HftV
        xjzLZj/kFW6GJSlJbV666cLj+O5MX9duMDkwITAJBgUrDgMCGgUABBQe1Gn+1f75q0/47MyAwPLyP25jogQQVsHBXKozr6eRuDRG
        ADLZUgICCAA=
        """

    private var subject: KeychainClientCertificateStore!
    private var addedID: String?

    override func setUpWithError() throws {
        try super.setUpWithError()
        subject = KeychainClientCertificateStore(accessGroup: nil,
                                                 detailsParser: DefaultClientCertificateDetailsParser())
        let pending = try subject.read(pkcs12: data(Self.identityPKCS12), password: Self.password)
        try subject.delete(id: pending.certificate.id)
    }

    override func tearDownWithError() throws {
        if let addedID {
            try subject.delete(id: addedID)
        }
        subject = nil
        addedID = nil
        try super.tearDownWithError()
    }

    func testRead_describesCertificateWithoutStoringIt() throws {
        let pending = try subject.read(pkcs12: data(Self.identityPKCS12), password: Self.password)

        XCTAssertEqual(pending.certificate.subject, "Unit Test Client")
        XCTAssertEqual(pending.certificate.id.count, 64)
        XCTAssertNotNil(pending.certificate.issuer)
        XCTAssertFalse(pending.certificate.isExpired())
        XCTAssertNotNil(pending.certificate.expirationDate)
        XCTAssertFalse(subject.certificates().contains { $0.id == pending.certificate.id })
    }

    func testRead_withWrongPassword_throws() {
        assertReadThrows(.wrongPasswordOrDamagedFile, Self.identityPKCS12, password: "wrong")
    }

    func testRead_withoutPrivateKey_throws() {
        assertReadThrows(.noIdentity, Self.certificateOnlyPKCS12, password: Self.password)
    }

    func testRead_withUnreadableFile_throws() {
        XCTAssertThrowsError(try subject.read(pkcs12: Data("garbage".utf8), password: "")) { error in
            XCTAssertEqual(error as? ClientCertificateError, .unreadableFile)
        }
    }

    func testAddListCredentialAndDelete() throws {
        let pending = try subject.read(pkcs12: data(Self.identityPKCS12), password: Self.password)
        let id = pending.certificate.id

        try subject.add(pending)
        addedID = id

        XCTAssertTrue(subject.certificates().contains(pending.certificate))
        XCTAssertNotNil(subject.credential(for: id)?.identity)
        XCTAssertThrowsError(try subject.add(pending)) { error in
            XCTAssertEqual(error as? ClientCertificateError, .alreadyImported)
        }

        try subject.delete(id: id)

        XCTAssertFalse(subject.certificates().contains { $0.id == id })
        XCTAssertNil(subject.credential(for: id))
        XCTAssertNoThrow(try subject.delete(id: id))
    }

    private func assertReadThrows(_ expected: ClientCertificateError,
                                  _ file: String,
                                  password: String,
                                  line: UInt = #line) {
        XCTAssertThrowsError(try subject.read(pkcs12: data(file), password: password), line: line) { error in
            XCTAssertEqual(error as? ClientCertificateError, expected, line: line)
        }
    }

    private func data(_ base64: String) -> Data {
        return Data(base64Encoded: base64, options: .ignoreUnknownCharacters) ?? Data()
    }
}
