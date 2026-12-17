import AppKit

protocol InWindowFindBarDelegate: AnyObject {
    func findBar(
        _ bar: InWindowFindBar,
        didSearch query: String,
        options: TextSearchOptions,
        forward: Bool,
        fromAnchor: Bool
    )
    func findBarDidClose(_ bar: InWindowFindBar)
}

final class InWindowFindBar: NSView {
    weak var delegate: InWindowFindBarDelegate?

    private let findField = NSSearchField()
    private let prevButton = NSButton()
    private let nextButton = NSButton()
    private let caseButton = NSButton()
    private let statusLabel = NSTextField(labelWithString: "")
    private let closeButton = NSButton()

    var searchOptions: TextSearchOptions {
        var options = TextSearchOptions()
        options.caseSensitive = caseButton.state == .on
        return options
    }

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        setupUI()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupUI() {
        wantsLayer = true

        findField.placeholderString = "Find"
        findField.sendsSearchStringImmediately = true
        findField.sendsWholeSearchString = true
        findField.target = self
        findField.action = #selector(findFieldChanged)
        findField.delegate = self
        findField.focusRingType = .none

        prevButton.bezelStyle = .accessoryBar
        prevButton.image = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: "Previous")
        prevButton.imagePosition = .imageOnly
        prevButton.target = self
        prevButton.action = #selector(findPrevious)
        prevButton.toolTip = "Find Previous"

        nextButton.bezelStyle = .accessoryBar
        nextButton.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: "Next")
        nextButton.imagePosition = .imageOnly
        nextButton.target = self
        nextButton.action = #selector(findNext)
        nextButton.toolTip = "Find Next"

        caseButton.setButtonType(.toggle)
        caseButton.bezelStyle = .accessoryBar
        caseButton.title = "Aa"
        caseButton.toolTip = "Case Sensitive"
        caseButton.target = self
        caseButton.action = #selector(findFieldChanged)

        closeButton.bezelStyle = .accessoryBar
        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close")
        closeButton.imagePosition = .imageOnly
        closeButton.target = self
        closeButton.action = #selector(closeBar)
        closeButton.toolTip = "Close"

        statusLabel.font = NSFont.systemFont(ofSize: 11)
        statusLabel.alignment = .right

        statusLabel.lineBreakMode = .byTruncatingTail
        findField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        findField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let controls = [findField, prevButton, nextButton, caseButton, statusLabel, closeButton]
        controls.forEach { $0.translatesAutoresizingMaskIntoConstraints = false }

        addSubview(findField)
        addSubview(prevButton)
        addSubview(nextButton)
        addSubview(caseButton)
        addSubview(statusLabel)
        addSubview(closeButton)

        NSLayoutConstraint.activate([
            findField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            findField.centerYAnchor.constraint(equalTo: centerYAnchor),
            findField.trailingAnchor.constraint(equalTo: prevButton.leadingAnchor, constant: -8),

            prevButton.trailingAnchor.constraint(equalTo: nextButton.leadingAnchor, constant: -2),
            prevButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            prevButton.widthAnchor.constraint(equalToConstant: 28),
            prevButton.heightAnchor.constraint(equalToConstant: 24),

            nextButton.trailingAnchor.constraint(equalTo: caseButton.leadingAnchor, constant: -6),
            nextButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            nextButton.widthAnchor.constraint(equalToConstant: 28),
            nextButton.heightAnchor.constraint(equalToConstant: 24),

            caseButton.trailingAnchor.constraint(equalTo: statusLabel.leadingAnchor, constant: -8),
            caseButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            caseButton.widthAnchor.constraint(equalToConstant: 32),

            statusLabel.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -8),
            statusLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            statusLabel.widthAnchor.constraint(equalToConstant: 96),

            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            closeButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 28),
            closeButton.heightAnchor.constraint(equalToConstant: 24)
        ])
    }

    func applyTheme(_ theme: EditorTheme) {
        layer?.backgroundColor = theme.tabBarBackground.cgColor
        findField.textColor = theme.text
        findField.backgroundColor = theme.uiControlBackground
        if let cell = findField.cell as? NSSearchFieldCell {
            cell.placeholderAttributedString = NSAttributedString(
                string: "Find",
                attributes: [.foregroundColor: theme.chromeText.withAlphaComponent(0.72)]
            )
        }
        statusLabel.textColor = theme.chromeText
        for button in [prevButton, nextButton, caseButton, closeButton] {
            button.contentTintColor = theme.tabTextSelected
        }
    }

    /// Shows `query` and moves the keyboard into the field. The field has to be
    /// on screen first: a hidden control cannot become first responder.
    func present(query: String) {
        findField.stringValue = query
        focusQuery(selectingAll: true)
        performSearch(forward: true, fromAnchor: true)
    }

    func focusQuery(selectingAll: Bool) {
        window?.makeFirstResponder(findField)
        guard let editor = findField.currentEditor() else { return }
        if selectingAll {
            editor.selectedRange = NSRange(location: 0, length: (findField.stringValue as NSString).length)
        }
    }

    /// Selecting a match in the document can take first responder away from the
    /// field editor. Put it back without moving the insertion point inside the query.
    func restoreTypingFocus(previous: NSResponder?, selectedRange: NSRange?) {
        guard let previous else { return }
        guard window?.firstResponder !== previous else { return }
        let typingInBar = previous === findField
            || (previous as? NSView)?.isDescendant(of: self) == true
            || previous === findField.currentEditor()
        guard typingInBar else { return }
        window?.makeFirstResponder(findField)
        if let selectedRange {
            findField.currentEditor()?.selectedRange = selectedRange
        }
    }

    var queryEditorSelectedRange: NSRange? {
        findField.currentEditor()?.selectedRange
    }

    func setStatus(_ text: String) {
        statusLabel.stringValue = text
    }

    var query: String { findField.stringValue }

    @objc private func findFieldChanged() {
        performSearch(forward: true, fromAnchor: true)
    }

    @objc private func findNext() {
        performSearch(forward: true, fromAnchor: false)
    }

    @objc private func findPrevious() {
        performSearch(forward: false, fromAnchor: false)
    }

    @objc private func closeBar() {
        delegate?.findBarDidClose(self)
    }

    private func performSearch(forward: Bool, fromAnchor: Bool) {
        delegate?.findBar(
            self,
            didSearch: findField.stringValue,
            options: searchOptions,
            forward: forward,
            fromAnchor: fromAnchor
        )
    }
}

extension InWindowFindBar: NSSearchFieldDelegate {
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:))
            || commandSelector == #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)) {
            let backward = NSApp.currentEvent?.modifierFlags.contains(.shift) == true
            performSearch(forward: !backward, fromAnchor: false)
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            closeBar()
            return true
        }
        return false
    }
}