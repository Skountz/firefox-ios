// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Common
import Shared
import UIKit
import UniformTypeIdentifiers

final class ClientCertificateSettingsViewController: ThemedTableViewController, UIDocumentPickerDelegate {
    private enum Section: Int, CaseIterable {
        case certificates
        case importCertificate
        case forgetChoices
    }

    private let viewModel: ClientCertificateSettingsViewModel

    override var shouldUsePrivateOverride: Bool { return true }
    override var shouldBeInPrivateTheme: Bool { return false }

    init(windowUUID: WindowUUID,
         viewModel: ClientCertificateSettingsViewModel? = nil) {
        self.viewModel = viewModel ?? ClientCertificateSettingsViewModel(manager: .shared)
        super.init(style: .grouped, windowUUID: windowUUID)
        title = .ClientCertificates.Settings.Title
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.register(cellType: ThemedSubtitleTableViewCell.self)
        tableView.register(ThemedTableSectionHeaderFooterView.self,
                           forHeaderFooterViewReuseIdentifier: ThemedTableSectionHeaderFooterView.cellIdentifier)
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedSectionFooterHeight = UITableView.automaticDimension
    }

    // MARK: - Table view

    override func numberOfSections(in tableView: UITableView) -> Int {
        return Section.allCases.count
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return Section(rawValue: section) == .certificates ? viewModel.certificates.count : 1
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let theme = currentTheme()
        guard let cell = tableView.dequeueReusableCell(
            withIdentifier: ThemedSubtitleTableViewCell.cellIdentifier,
            for: indexPath
        ) as? ThemedSubtitleTableViewCell else { return UITableViewCell() }

        cell.applyTheme(theme: theme)
        var content = UIListContentConfiguration.subtitleCell()
        content.textProperties.font = FXFontStyles.Regular.body.scaledFont()
        content.secondaryTextProperties.font = FXFontStyles.Regular.footnote.scaledFont()
        content.textProperties.color = theme.colors.textPrimary
        content.secondaryTextProperties.color = theme.colors.textSecondary
        cell.accessibilityTraits = .button

        switch Section(rawValue: indexPath.section) {
        case .certificates:
            let certificate = viewModel.certificates[indexPath.row]
            content.text = certificate.displayTitle()
            content.secondaryText = certificate.displayDetails()
            cell.accessibilityHint = .ClientCertificates.Settings.RemoveHint
        case .importCertificate:
            content.text = .ClientCertificates.Settings.ImportButton
            content.textProperties.color = theme.colors.actionPrimary
            cell.accessibilityIdentifier = AccessibilityIdentifiers.Settings.ClientCertificates.importButton
        case .forgetChoices:
            content.text = .ClientCertificates.Settings.ForgetChoicesButton
            content.textProperties.color = viewModel.canForgetChoices
                ? theme.colors.actionPrimary
                : theme.colors.textDisabled
            cell.accessibilityTraits = viewModel.canForgetChoices ? .button : [.button, .notEnabled]
            cell.accessibilityIdentifier = AccessibilityIdentifiers.Settings.ClientCertificates.forgetChoicesButton
        case .none:
            break
        }
        cell.contentConfiguration = content
        return cell
    }

    override func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView? {
        let footer = super.tableView(tableView, viewForFooterInSection: section) as? ThemedTableSectionHeaderFooterView
        switch Section(rawValue: section) {
        case .importCertificate: footer?.titleLabel.text = .ClientCertificates.Settings.ImportFooter
        case .forgetChoices: footer?.titleLabel.text = .ClientCertificates.Settings.ForgetChoicesFooter
        case .certificates, .none: footer?.titleLabel.text = nil
        }
        footer?.titleLabel.numberOfLines = 0
        footer?.titleAlignment = .top
        return footer
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch Section(rawValue: indexPath.section) {
        case .certificates:
            confirmRemoval(of: viewModel.certificates[indexPath.row])
        case .importCertificate:
            pickFile()
        case .forgetChoices:
            guard viewModel.canForgetChoices else { return }
            Task {
                await viewModel.forgetChoices()
                tableView.reloadData()
            }
        case .none:
            break
        }
    }

    override func tableView(
        _ tableView: UITableView,
        trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        guard Section(rawValue: indexPath.section) == .certificates else { return nil }
        let certificate = viewModel.certificates[indexPath.row]
        let remove = UIContextualAction(style: .destructive,
                                        title: .ClientCertificates.Remove.Button) { [weak self] _, _, done in
            self?.confirmRemoval(of: certificate)
            done(false)
        }
        return UISwipeActionsConfiguration(actions: [remove])
    }

    // MARK: - Import

    private func pickFile() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.pkcs12], asCopy: true)
        picker.delegate = self
        present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        do {
            askPassword(for: try viewModel.consumeFile(at: url))
        } catch {
            show(error)
        }
    }

    private func askPassword(for data: Data) {
        let alert = UIAlertController(title: .ClientCertificates.Import.PasswordTitle,
                                      message: .ClientCertificates.Import.PasswordMessage,
                                      preferredStyle: .alert)
        alert.addTextField { field in
            field.isSecureTextEntry = true
            field.textContentType = .oneTimeCode // Keeps iOS from offering to save or fill this password.
            field.accessibilityLabel = .ClientCertificates.Import.PasswordTitle
        }
        alert.addAction(UIAlertAction(title: .ClientCertificates.CancelButton, style: .cancel))
        alert.addAction(UIAlertAction(title: .ClientCertificates.Import.ContinueButton,
                                      style: .default) { [weak self, weak alert] _ in
            guard let self else { return }
            do {
                let password = alert?.textFields?.first?.text ?? ""
                confirmImport(of: try viewModel.read(pkcs12: data, password: password))
            } catch {
                show(error)
            }
        })
        present(alert, animated: true)
    }

    private func confirmImport(of pending: PendingClientCertificate) {
        let certificate = pending.certificate
        let alert = UIAlertController(
            title: String(format: .ClientCertificates.Import.ConfirmTitle, certificate.displayTitle()),
            message: certificate.displayDetails(),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: .ClientCertificates.CancelButton, style: .cancel))
        alert.addAction(UIAlertAction(title: .ClientCertificates.Import.ConfirmButton,
                                      style: .default) { [weak self] _ in
            guard let self else { return }
            do {
                try viewModel.add(pending)
                tableView.reloadData()
            } catch {
                show(error)
            }
        })
        present(alert, animated: true)
    }

    // MARK: - Removal

    private func confirmRemoval(of certificate: ClientCertificate) {
        let alert = UIAlertController(
            title: String(format: .ClientCertificates.Remove.Title, certificate.subject),
            message: .ClientCertificates.Remove.Message,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: .ClientCertificates.CancelButton, style: .cancel))
        alert.addAction(UIAlertAction(title: .ClientCertificates.Remove.Button,
                                      style: .destructive) { [weak self] _ in
            Task {
                guard let self else { return }
                do {
                    try await self.viewModel.remove(certificate)
                } catch {
                    self.show(error)
                }
                self.tableView.reloadData()
            }
        })
        present(alert, animated: true)
    }

    private func show(_ error: Error) {
        let alert = UIAlertController(title: nil,
                                      message: ClientCertificateSettingsViewModel.message(for: error),
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: .OKString, style: .default))
        present(alert, animated: true)
    }
}
