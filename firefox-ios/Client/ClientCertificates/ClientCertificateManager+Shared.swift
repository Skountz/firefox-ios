// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Common
import Foundation
import Shared
import WebEngine

extension ClientCertificateManager {
    static let shared = ClientCertificateManager(
        // Never fall back to the default access group, which extensions can read.
        store: KeychainClientCertificateStore(accessGroup: keychainAccessGroup ?? "unavailable",
                                              detailsParser: DefaultClientCertificateDetailsParser()),
        connectionResetter: DefaultClientCertificateConnectionResetter(),
        isFeatureAvailable: {
            // Removing a certificate relies on resetting connections, which needs iOS 17.
            guard #available(iOS 17.0, *), keychainAccessGroup != nil else { return false }
            let featureFlags: FeatureFlagProviding = AppContainer.shared.resolve()
            return featureFlags.isEnabled(.clientCertificates)
        }
    )

    /// Must match the second entry of `keychain-access-groups` in the application entitlements.
    private static var keychainAccessGroup: String? {
        guard let prefix = Bundle.main.object(forInfoDictionaryKey: "MozDevelopmentTeam") as? String else { return nil }
        return AppInfo.keychainAccessGroupWithPrefix(prefix) + ".clientcertificates"
    }
}

struct DefaultClientCertificateConnectionResetter: ClientCertificateConnectionResetting {
    func resetConnections() async {
        guard #available(iOS 17.0, *) else { return }
        let windowManager: WindowManager = AppContainer.shared.resolve()
        let tabManagers = windowManager.allWindowTabManagers()

        // The same order as a VPN change: web views must be gone before WebKit's sessions are dropped.
        for tabManager in tabManagers {
            await tabManager.tearDownWebViewsForProxyChange()
        }
        DefaultWKEngineConfigurationProvider.resetNetworkSessions()
        for tabManager in tabManagers {
            tabManager.restoreSelectedTabForProxyChange()
        }
    }
}
