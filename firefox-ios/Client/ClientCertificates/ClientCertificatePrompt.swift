// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Common
import Shared
import UIKit

@MainActor
enum ClientCertificatePrompt {
    private static let presentationPollInterval: UInt64 = 250_000_000
    private static let presentationPollLimit = 480

    /// Returns `nil` if the user couldn't be asked or the prompt went away without an answer.
    static func ask(from presenter: UIViewController,
                    windowUUID: WindowUUID,
                    origin: ClientCertificateOrigin,
                    certificates: [ClientCertificate],
                    isStillWanted: @MainActor () -> Bool) async -> ClientCertificateChoice? {
        // Tabs reload behind Settings after certificates change, so wait for it to be dismissed.
        let canPresent = await waitUntil(
            { presenter.presentedViewController == nil && presenter.viewIfLoaded?.window != nil },
            while: isStillWanted,
            attempts: presentationPollLimit,
            pause: { try? await Task.sleep(nanoseconds: presentationPollInterval) }
        )
        guard canPresent else { return nil }

        return await withCheckedContinuation { continuation in
            let answer = ClientCertificatePromptAnswer { continuation.resume(returning: $0) }
            let picker = ClientCertificatePickerViewController(windowUUID: windowUUID,
                                                               origin: origin,
                                                               certificates: certificates,
                                                               answer: answer)
            presenter.present(picker.embeddedForPresentation(), animated: true)
        }
    }

    /// Returns `true` once `isReady` holds, or `false` if it is no longer wanted or the attempts run out.
    static func waitUntil(_ isReady: @MainActor () -> Bool,
                          while isStillWanted: @MainActor () -> Bool,
                          attempts: Int,
                          pause: @MainActor () async -> Void) async -> Bool {
        for _ in 0..<attempts {
            guard isStillWanted() else { return false }
            if isReady() { return true }
            await pause()
        }
        return false
    }
}

/// Delivers an answer exactly once. The picker owns it, so if the picker is discarded without
/// a tap it is released and reports no answer, and WebKit's challenge still gets completed.
@MainActor
final class ClientCertificatePromptAnswer {
    private var onAnswer: (@Sendable (ClientCertificateChoice?) -> Void)?

    init(onAnswer: @escaping @Sendable (ClientCertificateChoice?) -> Void) {
        self.onAnswer = onAnswer
    }

    deinit {
        onAnswer?(nil)
    }

    func resolve(_ choice: ClientCertificateChoice?) {
        onAnswer?(choice)
        onAnswer = nil
    }
}

extension ClientCertificate {
    func displayTitle(at date: Date = Date()) -> String {
        return isExpired(at: date) ? String(format: .ClientCertificates.ExpiredName, subject) : subject
    }

    /// The issuer and expiry date, to tell apart certificates sharing a name.
    func displayDetails(at date: Date = Date()) -> String {
        var lines = [String]()
        if let issuer {
            lines.append(String(format: .ClientCertificates.Settings.IssuedBy, issuer))
        }
        if let expirationDate {
            let formatted = DateFormatter.localizedString(from: expirationDate, dateStyle: .medium, timeStyle: .none)
            let format: String = isExpired(at: date)
                ? .ClientCertificates.Settings.ExpiredOn
                : .ClientCertificates.Settings.ExpiresOn
            lines.append(String(format: format, formatted))
        }
        return lines.joined(separator: "\n")
    }
}
