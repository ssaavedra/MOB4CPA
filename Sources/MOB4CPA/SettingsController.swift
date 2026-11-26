import AppKit
import PersonalCore

/// Provider visibility and order, plus what the menu bar shows. Every change applies immediately,
/// except the proxy address and key, which are checked and written to the Keychain on Save.
@MainActor
final class SettingsController: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate {
    var onChange: ((PersonalSettings) -> Void)?
    var onProxyChange: (() -> Void)?
    var onClose: (() -> Void)?
    private var settings: PersonalSettings
    private let subtitle: (MenuProvider) -> (text: String, available: Bool)
    private let table = NSTableView()
    private let barProvider = NSPopUpButton()
    private let barPercent = NSPopUpButton()
    private let showIcon = NSSwitch()
    private let showBars = NSSwitch()
    private let refresh = NSPopUpButton()
    private let proxyURL = NSTextField()
    private let proxyKey = NSSecureTextField()
    private let proxyStatus = NSTextField(labelWithString: "")
    private static let dragType = NSPasteboard.PasteboardType("eu.ssaavedra.utils.oss.mob4cpa.provider")

    init(settings: PersonalSettings, subtitle: @escaping (MenuProvider) -> (text: String, available: Bool)) {
        self.settings = settings
        self.subtitle = subtitle
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 400),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false)
        window.title = L10n.tr("Settings")
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        self.build(in: window)
        window.center()
    }

    required init?(coder: NSCoder) { nil }

    func reloadSubtitles() { self.table.reloadData() }

    func windowWillClose(_ notification: Notification) { self.onClose?() }

    private func build(in window: NSWindow) {
        let column = NSTableColumn(identifier: .init("provider"))
        self.table.addTableColumn(column)
        self.table.headerView = nil
        self.table.rowHeight = 44
        self.table.style = .inset
        self.table.dataSource = self
        self.table.delegate = self
        self.table.registerForDraggedTypes([Self.dragType])
        self.table.draggingDestinationFeedbackStyle = .gap
        let scroll = NSScrollView()
        scroll.documentView = self.table
        scroll.hasVerticalScroller = false
        scroll.borderType = .noBorder
        scroll.drawsBackground = false

        self.barProvider.addItems(withTitles: [L10n.tr("Selected tab"), L10n.tr("Highest usage")]
            + MenuProvider.allCases.map(\.title))
        self.barPercent.addItems(withTitles: BarPercent.allCases.map(\.title))
        self.refresh.addItems(withTitles: PersonalSettings.refreshChoices.map { L10n.tr("%ld minutes", $0) })
        for control in [self.barProvider, self.barPercent, self.refresh, self.showIcon, self.showBars] {
            control.target = self
            control.action = #selector(self.barChanged)
        }
        self.showIcon.controlSize = .small
        self.showBars.controlSize = .small
        self.showIcon.setAccessibilityLabel(L10n.tr("Provider icon"))
        self.showBars.setAccessibilityLabel(L10n.tr("5-hour and weekly meters"))
        self.syncControls()

        let grid = NSGridView(views: [
            [Self.label(L10n.tr("Show")), self.barProvider],
            [Self.label(L10n.tr("Provider icon")), self.showIcon],
            [Self.label(L10n.tr("5-hour and weekly meters")), self.showBars],
            [Self.label(L10n.tr("Percentage")), self.barPercent],
            [Self.label(L10n.tr("Refresh every")), self.refresh],
        ])
        grid.column(at: 0).xPlacement = .leading
        grid.column(at: 1).xPlacement = .trailing
        grid.rowSpacing = 10
        grid.rowAlignment = .firstBaseline
        for row in [1, 2] {
            grid.row(at: row).rowAlignment = .none
            grid.row(at: row).yPlacement = .center
        }

        let stored = ProxyConfiguration.resolve()
        self.proxyURL.stringValue = stored.url
        self.proxyURL.placeholderString = ProxyConfiguration.defaultURL
        self.proxyKey.stringValue = stored.key
        self.proxyKey.placeholderString = L10n.tr("Management key")
        for field in [self.proxyURL, self.proxyKey] {
            field.target = self
            field.action = #selector(self.saveProxy)
        }
        self.proxyURL.setAccessibilityLabel(L10n.tr("Proxy URL"))
        self.proxyKey.setAccessibilityLabel(L10n.tr("Management key"))
        self.proxyStatus.font = .systemFont(ofSize: 11)
        self.proxyStatus.lineBreakMode = .byTruncatingTail
        let save = NSButton(title: L10n.tr("Save"), target: self, action: #selector(self.saveProxy))
        save.bezelStyle = .push
        let proxyGrid = NSGridView(views: [
            [Self.label(L10n.tr("URL")), self.proxyURL],
            [Self.label(L10n.tr("Key")), self.proxyKey],
        ])
        proxyGrid.column(at: 0).xPlacement = .leading
        proxyGrid.rowSpacing = 8
        proxyGrid.rowAlignment = .firstBaseline
        let proxyActions = NSStackView(views: [self.proxyStatus, NSView(), save])
        proxyActions.spacing = 8

        let stack = NSStackView(views: [
            Self.caption(L10n.tr("Show in menu · drag to reorder")),
            scroll,
            Self.caption(L10n.tr("Menu bar")),
            grid,
            Self.caption(L10n.tr("Proxy · saved in the Keychain")),
            proxyGrid,
            proxyActions,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.setCustomSpacing(18, after: scroll)
        stack.setCustomSpacing(18, after: grid)
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 20, bottom: 20, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(stack)
        window.contentView = content
        let rows = CGFloat(MenuProvider.allCases.count)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40),
            scroll.heightAnchor.constraint(equalToConstant: rows * 44 + 12),
            grid.widthAnchor.constraint(equalTo: scroll.widthAnchor),
            proxyGrid.widthAnchor.constraint(equalTo: scroll.widthAnchor),
            proxyActions.widthAnchor.constraint(equalTo: scroll.widthAnchor),
            self.proxyURL.widthAnchor.constraint(greaterThanOrEqualToConstant: 300),
            content.widthAnchor.constraint(equalToConstant: 460),
        ])
        // Size the window to its content so the grid rows do not stretch.
        window.setContentSize(content.fittingSize)
    }

    private func syncControls() {
        self.barProvider.selectItem(at: BarMode.choices.firstIndex(of: self.settings.barMode) ?? 0)
        self.showIcon.state = self.settings.showIcon ? .on : .off
        self.showBars.state = self.settings.showBars ? .on : .off
        self.barPercent.selectItem(at: BarPercent.allCases.firstIndex(of: self.settings.barPercent) ?? 0)
        self.refresh.selectItem(at: PersonalSettings.refreshChoices.firstIndex(of: self.settings.refreshMinutes) ?? 0)
    }

    @objc private func barChanged() {
        self.settings.barMode = BarMode.choices[max(0, self.barProvider.indexOfSelectedItem)]
        self.settings.showIcon = self.showIcon.state == .on
        self.settings.showBars = self.showBars.state == .on
        self.settings.barPercent = BarPercent.allCases[max(0, self.barPercent.indexOfSelectedItem)]
        self.settings.refreshMinutes = PersonalSettings.refreshChoices[max(0, self.refresh.indexOfSelectedItem)]
        self.onChange?(self.settings)
    }

    @objc private func saveProxy() {
        let url = self.proxyURL.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = self.proxyKey.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let valid = ProxyConfiguration.validate(url) else {
            return self.proxyStatus(PersonalError.invalidURL.localizedDescription, failed: true)
        }
        guard !key.isEmpty else {
            return self.proxyStatus(PersonalError.missingCredential.localizedDescription, failed: true)
        }
        do {
            try ProxyKeychain().save(ProxyConfiguration(url: valid.absoluteString, key: key))
        } catch {
            return self.proxyStatus(error.localizedDescription, failed: true)
        }
        self.proxyURL.stringValue = valid.absoluteString
        self.proxyStatus(L10n.tr("Saved. Reconnecting…"), failed: false)
        self.onProxyChange?()
    }

    private func proxyStatus(_ text: String, failed: Bool) {
        self.proxyStatus.stringValue = text
        self.proxyStatus.toolTip = text
        self.proxyStatus.textColor = failed ? .systemRed : .secondaryLabelColor
    }

    @objc private func toggled(_ sender: NSSwitch) {
        let provider = self.settings.order[sender.tag]
        if sender.state == .on { self.settings.hidden.remove(provider) } else { self.settings.hidden.insert(provider) }
        self.onChange?(self.settings)
    }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int { self.settings.order.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let provider = self.settings.order[row]
        let info = self.subtitle(provider)
        let cell = NSView()
        let icon = NSImageView(image: Icons.provider(provider, size: 18) ?? NSImage())
        icon.contentTintColor = .labelColor
        let name = NSTextField(labelWithString: provider.title)
        let detail = NSTextField(labelWithString: info.text)
        detail.font = .systemFont(ofSize: 11)
        detail.textColor = info.available ? .secondaryLabelColor : .systemRed
        let text = NSStackView(views: [name, detail])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 1
        let toggle = NSSwitch()
        toggle.controlSize = .small
        toggle.state = self.settings.hidden.contains(provider) || !info.available ? .off : .on
        toggle.isEnabled = info.available
        toggle.tag = row
        toggle.target = self
        toggle.action = #selector(self.toggled(_:))
        toggle.setAccessibilityLabel(L10n.tr("Show %@", provider.title))
        let row = NSStackView(views: [icon, text, NSView(), toggle])
        row.spacing = 10
        row.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
            row.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
            row.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 18),
        ])
        return cell
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { false }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
        let item = NSPasteboardItem()
        item.setString(String(row), forType: Self.dragType)
        return item
    }

    func tableView(
        _ tableView: NSTableView,
        validateDrop info: any NSDraggingInfo,
        proposedRow row: Int,
        proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation
    {
        dropOperation == .above ? .move : []
    }

    func tableView(
        _ tableView: NSTableView,
        acceptDrop info: any NSDraggingInfo,
        row: Int,
        dropOperation: NSTableView.DropOperation) -> Bool
    {
        guard let value = info.draggingPasteboard.pasteboardItems?.first?.string(forType: Self.dragType),
              let source = Int(value), self.settings.order.indices.contains(source) else { return false }
        let provider = self.settings.order.remove(at: source)
        self.settings.order.insert(provider, at: source < row ? row - 1 : row)
        tableView.reloadData()
        self.onChange?(self.settings)
        return true
    }

    private static func label(_ text: String) -> NSTextField { NSTextField(labelWithString: text) }

    private static func caption(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: 11.5, weight: .medium)
        field.textColor = .secondaryLabelColor
        return field
    }
}
