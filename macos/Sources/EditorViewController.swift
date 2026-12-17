import AppKit
import WebKit

protocol EditorViewControllerDelegate: AnyObject {
    func editorDidChange(_ controller: EditorViewController)
    func editorSelectionDidChange(_ controller: EditorViewController)
    func editorWantsClose(_ controller: EditorViewController) -> Bool
}

final class EditorViewController: NSViewController, NSTextViewDelegate {
    let document: EditorDocument
    weak var delegate: EditorViewControllerDelegate?

    private(set) var scrollView: NSScrollView!
    private(set) var textView: NSTextView!
    private var lineNumberGutter: LineNumberGutterView?
    private var lineHighlightLayoutManager: LineHighlightLayoutManager?
    private var statusBar: NSView!
    private var lineColLabel = NSTextField(labelWithString: "Ln 1, Col 1")
    private var languageLabel = NSTextField(labelWithString: "Plain Text")
    private var encodingLabel = NSTextField(labelWithString: "UTF-8")
    private var lineEndingLabel = NSTextField(labelWithString: "LF")
    private var charCountLabel = NSTextField(labelWithString: "0 characters")
    private var highlighter: SyntaxHighlighter?
    private let inWindowFindBar = InWindowFindBar()
    private var isFindBarVisible = false
    private let findBarHeight: CGFloat = 36
    /// Caret where the current query started. Typing refines from here instead of
    /// skipping the match that was just selected.
    private var findAnchor = 0
    private var isSelectingSearchMatch = false
    private var highlightedFindRanges: [NSRange] = []
    private let findHighlightLimit = 500
    private var fileChangeMonitor = FileChangeMonitor()
    private var autoSaveManager: AutoSaveManager!
    private var isPromptingForExternalChange = false
    private var hasLoadedDocumentIntoView = false
    private var isApplyingPresentation = false
    private var pendingEditRange: NSRange?
    private var pendingEditDelta = 0
    private var pendingLineEndingDetection = false
    private var previewWebView: WKWebView?
    private var previewDivider: NSView?
    private(set) var isMarkdownPreviewVisible = false
    private var previewTimer: Timer?

    init(document: EditorDocument) {
        self.document = document
        super.init(nibName: nil, bundle: nil)
        autoSaveManager = AutoSaveManager(editor: self)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        previewTimer?.invalidate()
        fileChangeMonitor.stop()
        autoSaveManager.stop()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        root.autoresizingMask = [.width, .height]

        let textStorage = NSTextStorage()
        let layoutManager = LineHighlightLayoutManager()
        let textContainer = NSTextContainer(containerSize: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        textContainer.widthTracksTextView = true
        layoutManager.addTextContainer(textContainer)
        textStorage.addLayoutManager(layoutManager)
        lineHighlightLayoutManager = layoutManager

        scrollView = NSScrollView(frame: NSRect(x: 0, y: 22, width: 900, height: 578))
        scrollView.autoresizingMask = [.width, .height]
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.hasVerticalRuler = false
        scrollView.rulersVisible = false
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        let initialTheme = EditorPreferences.shared.effectiveTheme
        scrollView.backgroundColor = initialTheme.background

        let contentSize = scrollView.contentSize
        textView = NSTextView(
            frame: NSRect(x: 0, y: 0, width: contentSize.width, height: contentSize.height),
            textContainer: textContainer
        )
        layoutManager.highlightTextView = textView
        scrollView.documentView = textView
        LargeFileSupport.configureScrollable(
            textView,
            scrollView: scrollView,
            wordWrap: EditorPreferences.shared.wordWrap
        )
        textView.delegate = self
        textView.isEditable = true
        textView.isSelectable = true
        textView.allowsUndo = true
        textView.drawsBackground = true
        textView.backgroundColor = initialTheme.background
        textView.textColor = initialTheme.text
        textView.insertionPointColor = initialTheme.text
        textView.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        textView.textContainerInset = NSSize(width: 8, height: 8)
        RichTextFormatting.configure(textView, richText: false)

        if let storage = textView.textStorage {
            let highlighter = SyntaxHighlighter(storage: storage)
            highlighter.attach(textView: textView)
            self.highlighter = highlighter
        }

        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(editorScrolled),
            name: NSView.boundsDidChangeNotification, object: scrollView.contentView
        )

        statusBar = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 22))
        statusBar.autoresizingMask = [.width, .maxYMargin]
        statusBar.wantsLayer = true

        lineColLabel.frame = NSRect(x: 10, y: 4, width: 90, height: 14)
        languageLabel.frame = NSRect(x: 105, y: 4, width: 90, height: 14)
        encodingLabel.frame = NSRect(x: 200, y: 4, width: 95, height: 14)
        lineEndingLabel.frame = NSRect(x: 300, y: 4, width: 50, height: 14)
        charCountLabel.frame = NSRect(x: 520, y: 4, width: 370, height: 14)
        charCountLabel.alignment = .right
        charCountLabel.autoresizingMask = [.minXMargin]

        for label in [lineColLabel, languageLabel, encodingLabel, lineEndingLabel, charCountLabel] {
            label.font = NSFont.systemFont(ofSize: 11)
            label.textColor = initialTheme.chromeText
            label.isBezeled = false
            label.isEditable = false
            label.drawsBackground = false
            statusBar.addSubview(label)
        }

        inWindowFindBar.isHidden = true
        inWindowFindBar.delegate = self
        root.addSubview(scrollView)
        root.addSubview(inWindowFindBar)
        root.addSubview(statusBar)
        view = root

        NotificationCenter.default.addObserver(
            self, selector: #selector(preferencesChanged),
            name: EditorPreferences.didChangeNotification, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(undoOrRedoPerformed),
            name: Notification.Name.NSUndoManagerDidUndoChange, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(undoOrRedoPerformed),
            name: Notification.Name.NSUndoManagerDidRedoChange, object: nil
        )
    }

    @objc private func undoOrRedoPerformed(_ notification: Notification) {
        guard let manager = notification.object as? UndoManager, manager === textView.undoManager else { return }
        guard !document.isRichText else { return }
        guard (textView.string as NSString).length <= LargeFileSupport.largeDocumentThreshold else { return }
        document.updateLineEndingFromEditorText(textView.string)
        let full = NSRange(location: 0, length: (textView.string as NSString).length)
        highlighter?.textDidChange(editedRange: full, delta: 0)
        updateStatusBar()
        lineNumberGutter?.needsDisplay = true
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        layoutEditorSubviews()
    }

    private func layoutEditorSubviews() {
        let w = view.bounds.width
        let h = view.bounds.height
        guard w > 0, h > 22 else { return }

        let statusHeight: CGFloat = 22
        statusBar.frame = NSRect(x: 0, y: 0, width: w, height: statusHeight)
        let findHeight: CGFloat = isFindBarVisible ? findBarHeight : 0
        inWindowFindBar.frame = NSRect(x: 0, y: h - findHeight, width: w, height: findBarHeight)
        inWindowFindBar.isHidden = findHeight == 0

        let editorBottom = statusHeight
        let editorHeight = max(0, h - statusHeight - findHeight)
        let showGutter = EditorPreferences.shared.showLineNumbers &&
            (textView.textStorage?.length ?? 0) <= LargeFileSupport.largeDocumentThreshold
        let previewWidth = isMarkdownPreviewVisible ? min(max(220, floor(w * 0.42)), max(0, w - 160)) : 0
        let editorWidth = w - previewWidth

        if showGutter, let gutter = lineNumberGutter {
            gutter.frame = NSRect(x: 0, y: editorBottom, width: LineNumberGutterView.width, height: editorHeight)
            gutter.isHidden = false
            scrollView.frame = NSRect(x: LineNumberGutterView.width, y: editorBottom, width: editorWidth - LineNumberGutterView.width, height: editorHeight)
        } else {
            lineNumberGutter?.isHidden = true
            scrollView.frame = NSRect(x: 0, y: editorBottom, width: editorWidth, height: editorHeight)
        }

        previewDivider?.frame = NSRect(x: editorWidth - 1, y: editorBottom, width: 1, height: editorHeight)
        previewDivider?.layer?.backgroundColor = EditorPreferences.shared.effectiveTheme.lineNumberText.cgColor
        previewDivider?.isHidden = !isMarkdownPreviewVisible
        previewWebView?.frame = NSRect(x: editorWidth, y: editorBottom, width: previewWidth, height: editorHeight)
        previewWebView?.isHidden = !isMarkdownPreviewVisible

        if textView.textContainer?.widthTracksTextView == true, let container = textView.textContainer {
            let width = scrollView.contentSize.width
            if width > 0 {
                container.containerSize = NSSize(width: width, height: CGFloat.greatestFiniteMagnitude)
            }
        }
    }

    func reloadFromDocument(force: Bool = false) {
        _ = view
        if hasLoadedDocumentIntoView && !force { return }
        hasLoadedDocumentIntoView = true

        let theme = EditorPreferences.shared.effectiveTheme
        RichTextFormatting.configure(textView, richText: document.isRichText)

        if document.isRichText, let rtf = document.rtfData,
           let attributed = NSAttributedString(rtf: rtf, documentAttributes: nil) {
            textView.textStorage?.setAttributedString(attributed)
        } else if document.isRichText {
            textView.textStorage?.setAttributedString(
                NSAttributedString(string: document.content, attributes: RichTextFormatting.storedAttributes())
            )
        } else {
            let font = EditorPreferences.shared.font
            let length = (document.content as NSString).length
            if length > LargeFileSupport.largeDocumentThreshold {
                let attributes = PlainTextEditing.largeDocumentAttributes(
                    font: font,
                    textColor: theme.text,
                    tabWidth: EditorPreferences.shared.tabWidth
                )
                textView.textStorage?.setAttributedString(
                    NSAttributedString(string: document.content, attributes: attributes)
                )
            } else {
                textView.font = font
                textView.textColor = theme.text
                textView.string = document.content
            }
        }

        textView.backgroundColor = theme.background
        textView.insertionPointColor = theme.text
        scrollView.backgroundColor = theme.background

        applyPreferences()
        LargeFileSupport.updateSizeToFitContent(textView: textView, scrollView: scrollView)
        updateStatusBar()
        textView.scrollRangeToVisible(NSRange(location: 0, length: 0))
        view.window?.makeFirstResponder(textView)
        textView.needsDisplay = true
        scrollView.needsDisplay = true
        configureFileMonitoring()
        autoSaveManager.start()
    }

    func syncDocument() {
        document.content = textView.string
        if document.isRichText {
            document.rtfData = RichTextFormatting.rtfData(from: textView)
        } else {
            document.rtfData = nil
        }
    }

    @objc func preferencesChanged() {
        applyPreferences()
        autoSaveManager.stop()
        autoSaveManager.start()
    }

    @objc private func editorScrolled() {
        refreshCurrentLineHighlight()
        highlighter?.visibleRangeDidChange()
    }

    func applyPreferences(wordWrap override: Bool? = nil) {
        isApplyingPresentation = true
        defer { isApplyingPresentation = false }

        let prefs = EditorPreferences.shared
        let theme = prefs.effectiveTheme
        let wordWrap = override ?? prefs.wordWrap
        let isLargeDocument = (textView.textStorage?.length ?? 0) > LargeFileSupport.largeDocumentThreshold
        inWindowFindBar.applyTheme(theme)

        RichTextFormatting.configure(textView, richText: document.isRichText)
        textView.backgroundColor = theme.background
        textView.insertionPointColor = theme.text
        scrollView.backgroundColor = theme.background
        scrollView.drawsBackground = true

        if document.isRichText {
            RichTextFormatting.applyTheme(theme, to: textView)
        } else {
            textView.selectedTextAttributes = [
                .backgroundColor: theme.selection,
                .foregroundColor: theme.text
            ]
            if isLargeDocument {
                var typing = textView.typingAttributes
                typing[.font] = prefs.font
                typing[.foregroundColor] = theme.text
                textView.typingAttributes = typing
                // Assigning font or textColor rewrites every character. Do that
                // only when the open document is not already showing them.
                if !PlainTextEditing.storageUses(font: prefs.font, in: textView) {
                    textView.font = prefs.font
                }
                if !PlainTextEditing.storageUses(color: theme.text, in: textView) {
                    textView.textColor = theme.text
                }
            } else {
                textView.font = prefs.font
                textView.textColor = theme.text
                textView.typingAttributes = [
                    .font: prefs.font,
                    .foregroundColor: theme.text
                ]
            }
            PlainTextEditing.applyTabWidth(to: textView, font: prefs.font, tabWidth: prefs.tabWidth, wordWrap: wordWrap)
            PlainTextEditing.configureInvisibles(on: textView, show: prefs.showInvisibles && !isLargeDocument)

            if let storage = textView.textStorage, storage.length > 0, !isLargeDocument {
                let range = NSRange(location: 0, length: storage.length)
                storage.addAttributes([
                    .font: prefs.font,
                    .foregroundColor: theme.text
                ], range: range)
            }
        }

        LargeFileSupport.configureScrollable(textView, scrollView: scrollView, wordWrap: wordWrap)

        if prefs.showLineNumbers && !isLargeDocument {
            if lineNumberGutter == nil {
                let gutter = LineNumberGutterView(textView: textView, scrollView: scrollView)
                lineNumberGutter = gutter
                view.addSubview(gutter, positioned: .below, relativeTo: scrollView)
            }
            lineNumberGutter?.theme = theme
            lineNumberGutter?.isHidden = false
            lineNumberGutter?.needsDisplay = true
        } else {
            lineNumberGutter?.isHidden = true
        }

        scrollView.hasVerticalRuler = false
        scrollView.rulersVisible = false
        scrollView.verticalRulerView = nil

        layoutEditorSubviews()

        LargeFileSupport.updateSizeToFitContent(textView: textView, scrollView: scrollView)
        textView.needsDisplay = true

        if document.isRichText {
            highlighter?.configure(language: .plain, theme: theme)
            lineHighlightLayoutManager?.isHighlightEnabled = false
            PlainTextEditing.configureInvisibles(on: textView, show: false)
        } else {
            highlighter?.configure(language: document.language, theme: theme)
            lineHighlightLayoutManager?.isHighlightEnabled = prefs.showCurrentLineHighlight && !isLargeDocument
            lineHighlightLayoutManager?.highlightColor = theme.currentLineHighlight
        }
        refreshCurrentLineHighlight()
        statusBar.layer?.backgroundColor = theme.lineNumberBackground.cgColor
        for label in [lineColLabel, languageLabel, encodingLabel, lineEndingLabel, charCountLabel] {
            label.textColor = theme.chromeText
        }
        updateStatusBar()
        if isMarkdownPreviewVisible {
            refreshMarkdownPreview()
        }
        if isFindBarVisible {
            refreshSearchHighlights()
        }
    }

    func toggleMarkdownPreview() {
        isMarkdownPreviewVisible.toggle()
        if isMarkdownPreviewVisible {
            installMarkdownPreview()
            refreshMarkdownPreview()
        } else {
            previewTimer?.invalidate()
            previewTimer = nil
            previewWebView?.isHidden = true
            previewDivider?.isHidden = true
        }
        layoutEditorSubviews()
    }

    private func installMarkdownPreview() {
        if previewDivider == nil {
            let divider = NSView()
            divider.wantsLayer = true
            view.addSubview(divider)
            previewDivider = divider
        }
        if previewWebView == nil {
            let web = WKWebView(frame: .zero)
            view.addSubview(web)
            previewWebView = web
        }
        let theme = EditorPreferences.shared.effectiveTheme
        previewDivider?.layer?.backgroundColor = theme.lineNumberText.cgColor
        previewWebView?.isHidden = false
        previewDivider?.isHidden = false
    }

    private func scheduleMarkdownPreview() {
        guard isMarkdownPreviewVisible else { return }
        previewTimer?.invalidate()
        previewTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: false) { [weak self] _ in
            self?.refreshMarkdownPreview()
        }
    }

    private func refreshMarkdownPreview() {
        guard isMarkdownPreviewVisible, let web = previewWebView else { return }
        let title = document.fileURL?.deletingPathExtension().lastPathComponent ?? "Preview"
        let style = markdownPageStyle(for: EditorPreferences.shared.effectiveTheme)
        let source = textView.string
        let html: String
        if (source as NSString).length > LargeFileSupport.largeDocumentThreshold {
            html = Markdown.htmlDocument(
                from: "Preview is not available for a document this large.",
                title: title,
                style: style
            )
        } else {
            html = Markdown.htmlDocument(from: source, title: title, style: style)
        }
        let base = document.fileURL?.deletingLastPathComponent()
        web.loadHTMLString(html, baseURL: base)
    }

    private func markdownPageStyle(for theme: EditorTheme) -> Markdown.PageStyle {
        let resolved = theme == .system ? EditorTheme.systemResolved : theme
        func hex(_ color: NSColor) -> String {
            let rgb = color.usingColorSpace(.sRGB) ?? color
            let red = Int((rgb.redComponent * 255).rounded())
            let green = Int((rgb.greenComponent * 255).rounded())
            let blue = Int((rgb.blueComponent * 255).rounded())
            return String(format: "#%02X%02X%02X", red, green, blue)
        }
        let codeBackground: String
        let accent: String
        let border: String
        switch resolved {
        case .dark:
            codeBackground = "#2A2A30"
            accent = "#8AB4FF"
            border = "#3A3A42"
        case .solarized:
            codeBackground = "#073642"
            accent = "#2AA198"
            border = "#586E75"
        case .sepia:
            codeBackground = "#EFE6D6"
            accent = "#8A5A12"
            border = "#D9CDB8"
        default:
            codeBackground = "#F3F4F6"
            accent = "#0B57D0"
            border = "#E4E4EA"
        }
        return Markdown.PageStyle(
            background: hex(resolved.background),
            foreground: hex(resolved.text),
            muted: hex(resolved.lineNumberText),
            codeBackground: codeBackground,
            accent: accent,
            border: border
        )
    }

    func updateStatusBar() {
        let length = textView.textStorage?.length ?? 0
        let location = min(textView.selectedRange().location, length)
        if length > LargeFileSupport.largeDocumentThreshold {
            lineColLabel.stringValue = "Offset \(location)"
        } else {
            let text = (textView.textStorage?.string ?? "") as NSString
            let line = Self.lineNumber(at: location, in: text)
            let lineStart = text.lineRange(for: NSRange(location: location, length: 0)).location
            let col = location - lineStart + 1
            lineColLabel.stringValue = "Ln \(line), Col \(col)"
        }
        languageLabel.stringValue = document.isRichText ? "Rich Text" : document.language.displayName
        encodingLabel.stringValue = document.isRichText ? "RTF" : TextEncoding.named(document.encoding)
        lineEndingLabel.stringValue = document.isRichText ? "" : document.lineEnding.displayName
        charCountLabel.stringValue = "\(length) characters"
    }

    func documentDidSave() {
        autoSaveManager.clearSnapshot()
        document.noteSavedToDisk()
        fileChangeMonitor.suppressBriefly()
        configureFileMonitoring()
    }

    func textDidChange(_ notification: Notification) {
        if isApplyingPresentation {
            updateStatusBar()
            return
        }

        // NSTextDidChangeNotification carries no edited range. The range was recorded
        // in shouldChangeTextIn, while the old text was still in the view.
        let hadRecordedEdit = pendingEditRange != nil
        let editedRange = pendingEditRange ?? textView.selectedRange()
        let delta = pendingEditDelta
        let detectLineEndings = pendingLineEndingDetection || !hadRecordedEdit
        pendingEditRange = nil
        pendingEditDelta = 0
        pendingLineEndingDetection = false

        if !document.isDirty {
            document.isDirty = true
            delegate?.editorDidChange(self)
        }

        if document.isRichText {
            RichTextFormatting.refreshDisplayColors(EditorPreferences.shared.effectiveTheme, to: textView)
        } else {
            if detectLineEndings {
                document.updateLineEndingFromEditorText(textView.string)
            }
            highlighter?.textDidChange(editedRange: editedRange, delta: delta)
        }

        updateStatusBar()
        lineNumberGutter?.needsDisplay = true
        refreshCurrentLineHighlight()
        scheduleMarkdownPreview()
        if isFindBarVisible {
            refreshSearchHighlights()
        }
    }

    private static func lineNumber(at location: Int, in text: NSString) -> Int {
        LineEnding.lineNumber(at: location, in: text)
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        if isFindBarVisible, !isSelectingSearchMatch, view.window?.firstResponder === textView {
            findAnchor = textView.selectedRange().location
        }
        if document.isRichText {
            RichTextFormatting.syncTypingAttributes(EditorPreferences.shared.effectiveTheme, to: textView)
        }
        updateStatusBar()
        refreshCurrentLineHighlight()
        delegate?.editorSelectionDidChange(self)
    }

    func textView(_ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?) -> Bool {
        guard !document.isRichText, let replacement = replacementString else { return true }
        if !PlainTextEditing.isProgrammaticEdit,
           PlainTextEditing.shouldHandlePairing(replacement),
           !PlainTextEditing.handlePairing(replacement, in: textView, range: affectedCharRange) {
            return false
        }
        noteAcceptedPlainTextEdit(replacedRange: affectedCharRange, replacement: replacement, in: textView)
        return true
    }

    private func noteAcceptedPlainTextEdit(replacedRange: NSRange, replacement: String, in textView: NSTextView) {
        let current = textView.string as NSString
        if LineEnding.editMayAffectLineEndings(in: current, replacedRange: replacedRange, replacement: replacement) {
            pendingLineEndingDetection = true
        }
        guard replacedRange.location != NSNotFound else { return }
        let newLength = (replacement as NSString).length
        let newRange = NSRange(location: replacedRange.location, length: newLength)
        if let existing = pendingEditRange {
            let start = min(existing.location, newRange.location)
            let end = max(NSMaxRange(existing), NSMaxRange(newRange))
            pendingEditRange = NSRange(location: start, length: end - start)
            pendingEditDelta += newLength - replacedRange.length
        } else {
            pendingEditRange = newRange
            pendingEditDelta = newLength - replacedRange.length
        }
    }

    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if document.isRichText {
            if commandSelector == #selector(NSStandardKeyBindingResponding.insertTab(_:)) {
                RichTextFormatting.adjustIndent(in: textView, deltaLevels: 1)
                return true
            }
            if commandSelector == #selector(NSStandardKeyBindingResponding.insertBacktab(_:)) {
                RichTextFormatting.adjustIndent(in: textView, deltaLevels: -1)
                return true
            }
            return false
        }

        if commandSelector == #selector(NSStandardKeyBindingResponding.insertTab(_:)) {
            PlainTextEditing.insertTab(in: textView)
            return true
        }
        if commandSelector == #selector(NSStandardKeyBindingResponding.insertBacktab(_:)) {
            PlainTextEditing.insertBacktab(in: textView)
            return true
        }
        if commandSelector == #selector(NSStandardKeyBindingResponding.insertNewline(_:)) {
            PlainTextEditing.insertNewlineWithAutoIndent(in: textView, lineEnding: document.lineEnding)
            return true
        }
        return false
    }

    private func refreshCurrentLineHighlight() {
        guard !document.isRichText else { return }
        lineHighlightLayoutManager?.invalidateCurrentLineHighlight()
    }

    private func configureFileMonitoring() {
        fileChangeMonitor.stop()
        document.ensureDiskBaseline()
        guard let url = document.fileURL else { return }
        fileChangeMonitor.watch(url: url) { [weak self] in
            self?.handleExternalFileChange()
        }
    }

    private func handleExternalFileChange() {
        guard !isPromptingForExternalChange, document.hasChangedOnDisk() else { return }
        isPromptingForExternalChange = true

        let missing = document.fileURL.map { !FileManager.default.fileExists(atPath: $0.path) } ?? false
        let alert = NSAlert()
        let name = document.displayName.replacingOccurrences(of: " •", with: "")
        if missing {
            alert.messageText = "File removed on disk"
            alert.informativeText = "\"\(name)\" was deleted or moved by another application."
        } else {
            alert.messageText = "File changed on disk"
            alert.informativeText = "\"\(name)\" was modified by another application."
        }
        alert.addButton(withTitle: "Reload")
        alert.addButton(withTitle: "Keep Current Version")
        let response = alert.runModal()
        isPromptingForExternalChange = false

        if response == .alertFirstButtonReturn {
            do {
                try document.reloadFromDisk()
                reloadFromDocument(force: true)
                document.noteSavedToDisk()
                fileChangeMonitor.suppressBriefly()
                delegate?.editorDidChange(self)
            } catch {
                let errorAlert = NSAlert()
                errorAlert.messageText = "Could not reload file"
                errorAlert.informativeText = error.localizedDescription
                errorAlert.runModal()
            }
        } else if !document.isDirty {
            document.isDirty = true
            delegate?.editorDidChange(self)
        }
    }

    var activeTextView: NSTextView { textView }

    func showFindBar() {
        let selection = textView.selectedRange()
        findAnchor = selection.location
        isFindBarVisible = true
        inWindowFindBar.applyTheme(EditorPreferences.shared.effectiveTheme)
        layoutEditorSubviews()
        inWindowFindBar.layoutSubtreeIfNeeded()
        let selected = (textView.string as NSString).substring(with: selection)
        let seed = selection.length > 0 && !TextSearch.containsLineBreak(selected) ? selected : inWindowFindBar.query
        inWindowFindBar.present(query: seed)
    }

    func hideFindBar() {
        isFindBarVisible = false
        clearSearchHighlights()
        inWindowFindBar.setStatus("")
        layoutEditorSubviews()
        view.window?.makeFirstResponder(textView)
    }

    func findNext() {
        if !isFindBarVisible {
            showFindBar()
            return
        }
        performFind(query: inWindowFindBar.query, options: inWindowFindBar.searchOptions, forward: true, fromAnchor: false)
    }

    func findPrevious() {
        if !isFindBarVisible {
            showFindBar()
            return
        }
        performFind(query: inWindowFindBar.query, options: inWindowFindBar.searchOptions, forward: false, fromAnchor: false)
    }

    private func performFind(query: String, options: TextSearchOptions, forward: Bool, fromAnchor: Bool) {
        guard !query.isEmpty else {
            clearSearchHighlights()
            inWindowFindBar.setStatus("")
            return
        }

        let content = textView.string as NSString
        let ranges = TextSearch.matchRanges(query, in: content, options: options)
        guard !ranges.isEmpty else {
            clearSearchHighlights()
            inWindowFindBar.setStatus("Not found")
            if !fromAnchor { NSSound.beep() }
            return
        }

        let index = searchMatchIndex(in: ranges, contentLength: content.length, forward: forward, fromAnchor: fromAnchor)
        applySearchHighlights(ranges, around: index)
        selectSearchMatch(ranges[index])
        inWindowFindBar.setStatus("\(index + 1) of \(ranges.count)")
    }

    /// Keeps the marks in step with an edit. Does not move the caret.
    private func refreshSearchHighlights() {
        let query = inWindowFindBar.query
        let options = inWindowFindBar.searchOptions
        guard !query.isEmpty else {
            clearSearchHighlights()
            inWindowFindBar.setStatus("")
            return
        }
        let content = textView.string as NSString
        let ranges = TextSearch.matchRanges(query, in: content, options: options)
        guard !ranges.isEmpty else {
            clearSearchHighlights()
            inWindowFindBar.setStatus("Not found")
            return
        }
        let selection = textView.selectedRange()
        let exact = ranges.firstIndex(where: { $0.location == selection.location && $0.length == selection.length })
        let index = exact
            ?? ranges.firstIndex(where: { NSMaxRange($0) > selection.location })
            ?? 0
        applySearchHighlights(ranges, around: index)
        if exact != nil {
            inWindowFindBar.setStatus("\(index + 1) of \(ranges.count)")
        } else {
            inWindowFindBar.setStatus("\(ranges.count) found")
        }
    }

    private func searchMatchIndex(in ranges: [NSRange], contentLength: Int, forward: Bool, fromAnchor: Bool) -> Int {
        if fromAnchor {
            let anchor = min(max(0, findAnchor), contentLength)
            return ranges.firstIndex(where: { NSMaxRange($0) > anchor }) ?? 0
        }
        let selection = textView.selectedRange()
        if forward {
            let after = min(selection.location + selection.length, contentLength)
            return ranges.firstIndex(where: { $0.location >= after }) ?? 0
        }
        return ranges.lastIndex(where: { $0.location < selection.location }) ?? (ranges.count - 1)
    }

    private func selectSearchMatch(_ range: NSRange) {
        let previous = view.window?.firstResponder
        let typedRange = inWindowFindBar.queryEditorSelectedRange
        isSelectingSearchMatch = true
        textView.setSelectedRange(range)
        textView.scrollRangeToVisible(range)
        textView.showFindIndicator(for: range)
        isSelectingSearchMatch = false
        inWindowFindBar.restoreTypingFocus(previous: previous, selectedRange: typedRange)
    }

    private func applySearchHighlights(_ ranges: [NSRange], around index: Int) {
        clearSearchHighlights()
        guard let layout = textView.layoutManager, !ranges.isEmpty else { return }
        let slice = highlightSlice(of: ranges, around: index)
        let color = searchHighlightColor()
        for range in slice {
            layout.addTemporaryAttribute(.backgroundColor, value: color, forCharacterRange: range)
        }
        highlightedFindRanges = Array(slice)
    }

    private func highlightSlice(of ranges: [NSRange], around index: Int) -> ArraySlice<NSRange> {
        guard ranges.count > findHighlightLimit else { return ranges[...] }
        let half = findHighlightLimit / 2
        var start = max(0, index - half)
        let end = min(ranges.count, start + findHighlightLimit)
        start = max(0, end - findHighlightLimit)
        return ranges[start..<end]
    }

    private func searchHighlightColor() -> NSColor {
        let theme = EditorPreferences.shared.effectiveTheme
        if theme.isDark {
            return NSColor(calibratedRed: 0.72, green: 0.55, blue: 0.12, alpha: 0.85)
        }
        return NSColor(calibratedRed: 1.0, green: 0.86, blue: 0.35, alpha: 0.95)
    }

    private func clearSearchHighlights() {
        guard let layout = textView.layoutManager else {
            highlightedFindRanges = []
            return
        }
        if document.isRichText {
            RichTextFormatting.refreshDisplayColors(EditorPreferences.shared.effectiveTheme, to: textView)
        } else {
            let length = textView.textStorage?.length ?? 0
            for range in highlightedFindRanges {
                let clamped = clampedRange(range, length: length)
                if clamped.length > 0 {
                    layout.removeTemporaryAttribute(.backgroundColor, forCharacterRange: clamped)
                }
            }
        }
        highlightedFindRanges = []
    }

    private func clampedRange(_ range: NSRange, length: Int) -> NSRange {
        guard range.location < length, range.location != NSNotFound else {
            return NSRange(location: min(max(0, length), length), length: 0)
        }
        let end = min(length, range.location + max(0, range.length))
        return NSRange(location: range.location, length: end - range.location)
    }

    func zoomIn() { EditorPreferences.shared.fontSize += 1 }
    func zoomOut() { EditorPreferences.shared.fontSize = max(8, EditorPreferences.shared.fontSize - 1) }

    func setLanguage(_ language: SyntaxLanguage) {
        guard !document.isRichText else { return }
        document.language = language
        applyPreferences()
    }

    func setRichTextMode(_ enabled: Bool) {
        syncDocument()
        if enabled && document.format == .plainText {
            document.format = .richText
            document.language = .plain
            let theme = EditorPreferences.shared.effectiveTheme
            textView.textStorage?.setAttributedString(
                NSAttributedString(string: document.content, attributes: RichTextFormatting.storedAttributes())
            )
            RichTextFormatting.applyTheme(theme, to: textView)
            document.rtfData = RichTextFormatting.rtfData(from: textView)
        } else if !enabled && document.format == .richText {
            document.format = .plainText
            document.content = textView.string
            document.rtfData = nil
            document.lineEnding = LineEnding.detect(in: document.content)
            document.lineEndingPolicy = EditorPreferences.shared.lineEndingOnSave
            document.language = SyntaxLanguage.detect(from: document.fileURL)
        }
        reloadFromDocument(force: true)
        delegate?.editorDidChange(self)
    }
}

extension EditorViewController: InWindowFindBarDelegate {
    func findBar(
        _ bar: InWindowFindBar,
        didSearch query: String,
        options: TextSearchOptions,
        forward: Bool,
        fromAnchor: Bool
    ) {
        performFind(query: query, options: options, forward: forward, fromAnchor: fromAnchor)
    }

    func findBarDidClose(_ bar: InWindowFindBar) {
        hideFindBar()
    }
}
