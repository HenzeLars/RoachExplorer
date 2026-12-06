import AppKit

/// The bulk rename sheet: a stack of rules applied top to bottom, and a live
/// preview of every old name against its new one. Clashes show in red and are
/// left alone when the rename runs. One file never gets here — that is the
/// inline editor in the table.
final class RenameSheet: NSWindow {
    /// One rename the sheet asks for: this file, this new name.
    struct Plan {
        let url: URL
        let newName: String
    }

    var onApply: (([Plan]) -> Void)?

    private let items: [FileItem]
    /// Every name in the folder, including the selection. A name is only
    /// free when its row actually changes, so unchanged items still count.
    private let folderNames: [String]

    private let titleLabel = NSTextField(labelWithString: "")
    private let rulesCaption = NSTextField(labelWithString: "Rules, applied top to bottom")
    private let rulesScroll = NSScrollView(frame: .zero)
    private let rulesStack = NSView(frame: .zero)
    private let addButton = NSButton(title: "+  Add rule", target: nil, action: nil)
    private let previewScroll = NSScrollView(frame: .zero)
    private let previewTable = NSTableView(frame: .zero)
    private let noteLabel = NSTextField(labelWithString:
        "Rules change the name, never the extension. Number replaces the digits at the end.")
    private let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)
    private let renameButton = NSButton(title: "Rename", target: nil, action: nil)

    /// The rule rows, top to bottom. The order is the order rules run in.
    private var rows: [RuleRowView] = []
    private weak var hostWindow: NSWindow?

    private let width: CGFloat = 540
    private let rowHeight: CGFloat = 30

    init(items: [FileItem], folderNames: [String]) {
        self.items = items
        self.folderNames = folderNames
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 470),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        title = "Rename \(items.count) Items"
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true

        let content = contentView ?? NSView()
        content.wantsLayer = true

        titleLabel.font = NSFont.boldSystemFont(ofSize: 13)
        titleLabel.stringValue = "Rename \(items.count) items"

        rulesCaption.font = NSFont.systemFont(ofSize: 11)
        rulesCaption.textColor = .secondaryLabelColor

        rulesScroll.borderType = .bezelBorder
        rulesScroll.hasVerticalScroller = true
        rulesScroll.autohidesScrollers = true
        rulesScroll.drawsBackground = false
        rulesScroll.documentView = rulesStack

        addButton.bezelStyle = .rounded
        addButton.controlSize = .small
        addButton.target = self
        addButton.action = #selector(addRuleClicked(_:))

        previewTable.usesAlternatingRowBackgroundColors = true
        previewTable.rowHeight = 20
        previewTable.intercellSpacing = NSSize(width: 4, height: 2)
        let oldColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("old"))
        oldColumn.title = "Current name"
        oldColumn.width = 232
        let newColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("new"))
        newColumn.title = "New name"
        newColumn.width = 232
        previewTable.addTableColumn(oldColumn)
        previewTable.addTableColumn(newColumn)
        previewTable.headerView = NSTableHeaderView()
        previewTable.dataSource = self
        previewTable.delegate = self
        previewScroll.borderType = .bezelBorder
        previewScroll.hasVerticalScroller = true
        previewScroll.documentView = previewTable

        noteLabel.font = NSFont.systemFont(ofSize: 11)
        noteLabel.textColor = .secondaryLabelColor
        noteLabel.lineBreakMode = .byTruncatingTail

        cancelButton.bezelStyle = .rounded
        cancelButton.target = self
        cancelButton.action = #selector(cancelClicked(_:))
        cancelButton.keyEquivalent = "\u{1b}"
        renameButton.bezelStyle = .rounded
        renameButton.keyEquivalent = "\r"
        renameButton.target = self
        renameButton.action = #selector(renameClicked(_:))

        for view in [titleLabel, rulesCaption, rulesScroll, addButton, previewScroll,
                     noteLabel, cancelButton, renameButton] {
            content.addSubview(view)
        }
        layoutContent()

        // One empty Replace rule, so the sheet explains itself on opening.
        addRuleRow(.replace(find: "", with: ""))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func present(in parent: NSWindow) {
        hostWindow = parent
        parent.beginSheet(self) { _ in }
        makeFirstResponder(nil)
    }

    // MARK: Layout

    private func layoutContent() {
        guard let content = contentView else { return }
        let w = content.frame.width
        let h = content.frame.height
        let margin: CGFloat = 20

        titleLabel.frame = NSRect(x: margin, y: h - 38, width: w - 2 * margin, height: 18)
        rulesCaption.frame = NSRect(x: margin, y: h - 62, width: w - 2 * margin, height: 14)

        let rulesHeight: CGFloat = 128
        rulesScroll.frame = NSRect(x: margin, y: h - 74 - rulesHeight, width: w - 2 * margin, height: rulesHeight)

        addButton.sizeToFit()
        let addWidth = max(addButton.frame.width, 100)
        addButton.frame = NSRect(x: margin, y: rulesScroll.frame.minY - 30, width: addWidth, height: 22)

        let previewTop = addButton.frame.minY - 10
        previewScroll.frame = NSRect(x: margin, y: 66, width: w - 2 * margin, height: previewTop - 66)

        noteLabel.frame = NSRect(x: margin, y: 46, width: w - 2 * margin, height: 14)

        cancelButton.sizeToFit()
        renameButton.sizeToFit()
        let buttonHeight: CGFloat = 24
        renameButton.frame = NSRect(x: w - margin - renameButton.frame.width, y: 14,
                                    width: renameButton.frame.width, height: buttonHeight)
        cancelButton.frame = NSRect(x: renameButton.frame.minX - 8 - cancelButton.frame.width,
                                    y: 14, width: cancelButton.frame.width, height: buttonHeight)

        layoutRuleRows()
    }

    private func layoutRuleRows() {
        let stackWidth = rulesScroll.contentSize.width
        let height = CGFloat(max(rows.count, 1)) * rowHeight + 8
        rulesStack.frame = NSRect(x: 0, y: 0, width: stackWidth, height: height)
        for (index, row) in rows.enumerated() {
            row.frame = NSRect(
                x: 0,
                y: height - CGFloat(index + 1) * rowHeight - 4,
                width: stackWidth,
                height: rowHeight - 4
            )
            row.layoutControls()
        }
    }

    // MARK: Rules

    @objc private func addRuleClicked(_ sender: NSButton) {
        addRuleRow(.replace(find: "", with: ""))
    }

    private func addRuleRow(_ rule: RenameRule) {
        let row = RuleRowView(rule: rule, onRuleChanged: { [weak self] in self?.recompute() })
        row.onRemove = { [weak self] in self?.removeRuleRow(row) }
        row.onMove = { [weak self] delta in self?.moveRuleRow(row, by: delta) }
        rows.append(row)
        rulesStack.addSubview(row)
        layoutRuleRows()
        recompute()
    }

    private func removeRuleRow(_ row: RuleRowView) {
        guard let index = rows.firstIndex(of: row) else { return }
        rows.remove(at: index)
        row.removeFromSuperview()
        layoutRuleRows()
        recompute()
    }

    private func moveRuleRow(_ row: RuleRowView, by delta: Int) {
        guard let index = rows.firstIndex(of: row) else { return }
        let target = index + delta
        guard rows.indices.contains(target) else { return }
        rows.swapAt(index, target)
        rows[target].removeFromSuperview()
        rows[index].removeFromSuperview()
        rulesStack.addSubview(rows[index])
        rulesStack.addSubview(rows[target])
        layoutRuleRows()
        recompute()
    }

    /// The rules that are switched on, top to bottom.
    private var enabledRules: [RenameRule] {
        rows.filter(\.isEnabled).map(\.rule)
    }

    // MARK: Preview

    private var preview: [(old: String, new: String, conflict: Bool)] = []

    private func recompute() {
        let names = items.map(\.name)
        let newNames = RenamePlan.newNames(of: names, rules: enabledRules)
        let clashes = RenamePlan.conflicts(oldNames: names, newNames: newNames, folderNames: folderNames)
        preview = zip(names, newNames).enumerated().map { index, pair in
            (old: pair.0, new: pair.1, conflict: clashes[index])
        }
        previewTable.reloadData()
        let renamesSomething = preview.contains { $0.old != $0.new && !$0.conflict }
        renameButton.isEnabled = renamesSomething
    }

    // MARK: Buttons

    @objc private func cancelClicked(_ sender: NSButton) {
        dismiss()
    }

    @objc private func renameClicked(_ sender: NSButton) {
        let plans = preview.enumerated().compactMap { index, entry -> Plan? in
            guard entry.old != entry.new, !entry.conflict else { return nil }
            return Plan(url: items[index].url, newName: entry.new)
        }
        guard !plans.isEmpty else {
            NSSound.beep()
            return
        }
        let handler = onApply
        dismiss()
        handler?(plans)
    }

    private func dismiss() {
        if let hostWindow {
            hostWindow.endSheet(self)
        }
        close()
    }
}

extension RenameSheet: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int {
        preview.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < preview.count else { return nil }
        let entry = preview[row]
        let text = tableColumn?.identifier.rawValue == "new" ? entry.new : entry.old
        let label = NSTextField(labelWithString: text)
        label.font = NSFont.systemFont(ofSize: 11)
        label.lineBreakMode = .byTruncatingMiddle
        if tableColumn?.identifier.rawValue == "new", entry.conflict {
            label.textColor = .systemRed
            label.toolTip = "This name is already taken. It will be left alone."
        }
        let cell = NSTableCellView()
        cell.addSubview(label)
        let columnWidth = tableColumn?.width ?? 200
        label.frame = NSRect(x: 2, y: 1, width: max(columnWidth - 8, 40), height: 18)
        label.autoresizingMask = [.width]
        cell.textField = label
        return cell
    }
}

/// One rule row: a switch, the kind, its fields, and move/remove buttons.
/// The fields depend on the kind and are rebuilt when it changes.
private final class RuleRowView: NSView {
    var rule: RenameRule
    var onRemove: (() -> Void)?
    var onMove: ((Int) -> Void)?

    private let onRuleChanged: () -> Void
    private let checkbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let kindPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let upButton = makeToolButton("chevron.up", "Move rule up")
    private let downButton = makeToolButton("chevron.down", "Move rule down")
    private let removeButton = makeToolButton("minus", "Remove rule")

    private var fieldViews: [NSView] = []
    private var firstField: NSTextField?
    private var secondField: NSTextField?
    private var casePopup: NSPopUpButton?
    private var kindIndex = 0

    private static let kinds = ["Replace", "Search & Replace", "Change Case", "Add Text", "Number"]

    var isEnabled: Bool {
        get { checkbox.state == .on }
        set { checkbox.state = newValue ? .on : .off }
    }

    init(rule: RenameRule, onRuleChanged: @escaping () -> Void) {
        self.rule = rule
        self.onRuleChanged = onRuleChanged
        super.init(frame: .zero)

        checkbox.target = self
        checkbox.action = #selector(toggled(_:))
        checkbox.state = .on

        kindPopup.addItems(withTitles: Self.kinds)
        kindPopup.target = self
        kindPopup.action = #selector(kindChanged(_:))
        kindPopup.controlSize = .small
        kindPopup.font = NSFont.systemFont(ofSize: 11)
        addSubview(kindPopup)
        addSubview(checkbox)

        for button in [upButton, downButton, removeButton] {
            button.target = self
            addSubview(button)
        }
        upButton.action = #selector(moveRuleUp(_:))
        downButton.action = #selector(moveRuleDown(_:))
        removeButton.action = #selector(removeClicked(_:))

        rebuildFields()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    private static func makeToolButton(_ symbol: String, _ label: String) -> NSButton {
        let button = NSButton(title: "", target: nil, action: nil)
        button.bezelStyle = NSButton.BezelStyle.shadowlessSquare
        button.isBordered = false
        button.imageScaling = .scaleProportionallyDown
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        button.toolTip = label
        button.setAccessibilityLabel(label)
        return button
    }

    func layoutControls() {
        let w = bounds.width
        let h = bounds.height
        checkbox.frame = NSRect(x: 2, y: (h - 16) / 2, width: 18, height: 16)
        kindPopup.frame = NSRect(x: 24, y: (h - 22) / 2, width: 138, height: 22)
        let buttonY = (h - 18) / 2
        upButton.frame = NSRect(x: w - 60, y: buttonY, width: 16, height: 18)
        downButton.frame = NSRect(x: w - 42, y: buttonY, width: 16, height: 18)
        removeButton.frame = NSRect(x: w - 24, y: buttonY, width: 16, height: 18)

        let fieldsX: CGFloat = 170
        let fieldsWidth = w - 66 - fieldsX
        let fieldHeight: CGFloat = 22
        let fieldY = (h - fieldHeight) / 2
        for view in fieldViews {
            if view === casePopup {
                view.frame = NSRect(x: fieldsX, y: fieldY, width: min(fieldsWidth, 170), height: fieldHeight)
            } else if view === firstField {
                let each = (fieldsWidth - 6) / 2
                view.frame = NSRect(x: fieldsX, y: fieldY, width: each, height: fieldHeight)
            } else if view === secondField {
                let each = (fieldsWidth - 6) / 2
                view.frame = NSRect(x: fieldsX + each + 6, y: fieldY, width: each, height: fieldHeight)
            }
        }
    }

    // MARK: Fields per kind

    @objc private func kindChanged(_ sender: NSPopUpButton) {
        kindIndex = sender.indexOfSelectedItem
        rule = defaultRule(for: kindIndex)
        rebuildFields()
        onRuleChanged()
    }

    private func defaultRule(for index: Int) -> RenameRule {
        switch index {
        case 1: return .regex(pattern: "", with: "")
        case 2: return .changeCase(.upper)
        case 3: return .addText(prefix: "", suffix: "")
        case 4: return .number(start: 1, padding: 0)
        default: return .replace(find: "", with: "")
        }
    }

    private func rebuildFields() {
        for view in fieldViews { view.removeFromSuperview() }
        fieldViews = []
        firstField = nil
        secondField = nil
        casePopup = nil

        // The kind popup and the stored index always agree with the rule.
        kindIndex = kindIndex(for: rule)
        kindPopup.selectItem(at: kindIndex)

        switch rule {
        case .replace, .regex:
            var isRegex = false
            if case .regex = rule { isRegex = true }
            let find = makeField(isRegex ? "pattern" : "text to find")
            let with = makeField(isRegex ? "replacement, $1 = group" : "new text")
            firstField = find
            secondField = with
            fieldViews = [find, with]
        case .changeCase:
            let popup = NSPopUpButton(frame: .zero, pullsDown: false)
            popup.addItems(withTitles: ["UPPERCASE", "lowercase", "Title Case"])
            popup.controlSize = .small
            popup.font = NSFont.systemFont(ofSize: 11)
            popup.target = self
            popup.action = #selector(caseChanged(_:))
            switch caseStyle(of: rule) {
            case .upper: popup.selectItem(at: 0)
            case .lower: popup.selectItem(at: 1)
            case .title: popup.selectItem(at: 2)
            }
            casePopup = popup
            fieldViews = [popup]
        case .addText:
            let prefix = makeField("in front")
            let suffix = makeField("behind")
            firstField = prefix
            secondField = suffix
            fieldViews = [prefix, suffix]
        case .number:
            let start = makeField("start at")
            start.integerValue = numberValue(of: rule) ?? 1
            let padding = makeField("digits, 0 = none")
            padding.integerValue = paddingValue(of: rule) ?? 0
            firstField = start
            secondField = padding
            fieldViews = [start, padding]
        }
        for view in fieldViews { addSubview(view) }
        layoutControls()
    }

    private func kindIndex(for rule: RenameRule) -> Int {
        switch rule {
        case .replace: return 0
        case .regex: return 1
        case .changeCase: return 2
        case .addText: return 3
        case .number: return 4
        }
    }

    private func makeField(_ placeholder: String) -> NSTextField {
        let field = NSTextField()
        field.placeholderString = placeholder
        field.bezelStyle = .roundedBezel
        field.font = NSFont.systemFont(ofSize: 11)
        field.controlSize = .small
        field.delegate = self
        field.target = self
        field.action = #selector(fieldChanged(_:))
        field.setAccessibilityLabel(placeholder)
        return field
    }

    private func caseStyle(of rule: RenameRule) -> RenameCaseStyle {
        if case .changeCase(let style) = rule { return style }
        return .upper
    }

    private func numberValue(of rule: RenameRule) -> Int? {
        if case .number(let start, _) = rule { return start }
        return nil
    }

    private func paddingValue(of rule: RenameRule) -> Int? {
        if case .number(_, let padding) = rule { return padding }
        return nil
    }

    // MARK: Actions

    @objc private func toggled(_ sender: NSButton) {
        onRuleChanged()
    }

    @objc private func fieldChanged(_ sender: NSTextField) {
        syncFields()
        onRuleChanged()
    }

    @objc private func caseChanged(_ sender: NSPopUpButton) {
        let style: RenameCaseStyle = sender.indexOfSelectedItem == 0 ? .upper
            : sender.indexOfSelectedItem == 1 ? .lower : .title
        rule = .changeCase(style)
        onRuleChanged()
    }

    @objc private func moveRuleUp(_ sender: NSButton) {
        onMove?(1)
    }

    @objc private func moveRuleDown(_ sender: NSButton) {
        onMove?(-1)
    }

    @objc private func removeClicked(_ sender: NSButton) {
        onRemove?()
    }

    /// Read the fields into `rule`. Garbage in the number fields keeps the
    /// last good value instead of renaming everything by accident.
    private func syncFields() {
        switch kindIndex {
        case 1:
            rule = .regex(pattern: firstField?.stringValue ?? "", with: secondField?.stringValue ?? "")
        case 3:
            rule = .addText(prefix: firstField?.stringValue ?? "", suffix: secondField?.stringValue ?? "")
        case 4:
            let start = firstField.flatMap { Int($0.stringValue) } ?? numberValue(of: rule) ?? 1
            let padding = max(0, secondField.flatMap { Int($0.stringValue) } ?? paddingValue(of: rule) ?? 0)
            rule = .number(start: start, padding: padding)
        default:
            rule = .replace(find: firstField?.stringValue ?? "", with: secondField?.stringValue ?? "")
        }
    }
}

extension RuleRowView: NSTextFieldDelegate {
    func controlTextDidChange(_ obj: Notification) {
        syncFields()
        onRuleChanged()
    }
}