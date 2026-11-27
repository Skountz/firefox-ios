// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Common
import Shared
import UIKit

/// Lists the imported certificates for a site asking for one. It is a list rather than an alert
/// so that it stays usable with many certificates and tells apart those sharing a name.
final class ClientCertificatePickerViewController: ThemedTableViewController {
    private let origin: ClientCertificateOrigin
    private let certificates: [ClientCertificate]
    private let answer: ClientCertificatePromptAnswer

    init(windowUUID: WindowUUID,
         origin: ClientCertificateOrigin,
         certificates: [ClientCertificate],
         answer: ClientCertificatePromptAnswer) {
        self.origin = origin
        self.certificates = certificates
        self.answer = answer
        super.init(style: .grouped, windowUUID: windowUUID)
        title = .ClientCertificates.Prompt.Title
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// A sheet on iPhone and a centered panel on iPad. It can't be swiped away, so that the site
    /// always gets an explicit answer.
    func embeddedForPresentation() -> UINavigationController {
        let navigationController = UINavigationController(rootViewController: self)
        navigationController.isModalInPresentation = true
        if UIDevice.current.userInterfaceIdiom == .pad {
            navigationController.modalPresentationStyle = .formSheet
        } else {
            navigationController.modalPresentationStyle = .pageSheet
            navigationController.sheetPresentationController?.detents = [.medium(), .large()]
            navigationController.sheetPresentationController?.prefersGrabberVisible = true
        }
        return navigationController
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.register(cellType: ThemedSubtitleTableViewCell.self)
        tableView.register(ThemedTableSectionHeaderFooterView.self,
                           forHeaderFooterViewReuseIdentifier: ThemedTableSectionHeaderFooterView.cellIdentifier)
        tableView.rowHeight = UITableView.automaticDimension
        tableView.sectionHeaderHeight = UITableView.automaticDimension
        tableView.estimatedSectionHeaderHeight = UITableView.automaticDimension

        // In the toolbar, refusing stays visible however long the list is.
        let dontSend = UIBarButtonItem(title: .ClientCertificates.Prompt.DontSendButton,
                                       style: .plain,
                                       target: self,
                                       action: #selector(didTapDontSend))
        dontSend.accessibilityIdentifier = AccessibilityIdentifiers.Settings.ClientCertificates.dontSendButton
        toolbarItems = [.flexibleSpace(), dontSend, .flexibleSpace()]
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setToolbarHidden(false, animated: false)
    }

    // MARK: - Table view

    override func numberOfSections(in tableView: UITableView) -> Int {
        return 1
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return certificates.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let theme = currentTheme()
        guard let cell = tableView.dequeueReusableCell(
            withIdentifier: ThemedSubtitleTableViewCell.cellIdentifier,
            for: indexPath
        ) as? ThemedSubtitleTableViewCell else { return UITableViewCell() }

        let certificate = certificates[indexPath.row]
        cell.applyTheme(theme: theme)
        var content = UIListContentConfiguration.subtitleCell()
        content.text = certificate.displayTitle()
        content.secondaryText = certificate.displayDetails()
        content.textProperties.font = FXFontStyles.Regular.body.scaledFont()
        content.secondaryTextProperties.font = FXFontStyles.Regular.footnote.scaledFont()
        content.textProperties.color = theme.colors.textPrimary
        content.secondaryTextProperties.color = theme.colors.textSecondary
        cell.contentConfiguration = content
        cell.accessibilityTraits = .button
        return cell
    }

    override func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        let header = super.tableView(tableView, viewForHeaderInSection: section) as? ThemedTableSectionHeaderFooterView
        header?.titleLabel.text = String(format: .ClientCertificates.Prompt.Message, origin.displayName)
        return header
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        finish(with: .send(certificateID: certificates[indexPath.row].id))
    }

    // MARK: - Answer

    @objc
    private func didTapDontSend() {
        finish(with: .decline)
    }

    private func finish(with choice: ClientCertificateChoice) {
        // Only the first tap counts.
        answer.resolve(choice)
        dismiss(animated: true)
    }
}
