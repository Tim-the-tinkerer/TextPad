import AppKit

enum TextViewEdits {
    /// A direct change to the text storage does not mark the document dirty and cannot be undone.
    static func replaceMatches(in textView: NSTextView, matches: [NSRange], with replacement: String) {
        guard let storage = textView.textStorage, !matches.isEmpty else { return }
        PlainTextEditing.isProgrammaticEdit = true
        defer { PlainTextEditing.isProgrammaticEdit = false }
        textView.undoManager?.beginUndoGrouping()
        storage.beginEditing()
        for range in matches.reversed() {
            if textView.shouldChangeText(in: range, replacementString: replacement) {
                storage.replaceCharacters(in: range, with: replacement)
            }
        }
        storage.endEditing()
        textView.undoManager?.endUndoGrouping()
        textView.didChangeText()
    }

    static func changeAttributes(in textView: NSTextView, range: NSRange, _ body: (NSTextStorage) -> Void) {
        guard let storage = textView.textStorage, range.length > 0 else { return }
        guard textView.shouldChangeText(in: range, replacementString: nil) else { return }
        textView.undoManager?.beginUndoGrouping()
        storage.beginEditing()
        body(storage)
        storage.endEditing()
        textView.undoManager?.endUndoGrouping()
        textView.didChangeText()
    }
}

enum PlainTextEditing {
    /// Set while Replace All is asking permission to edit, so a one-character replacement is not paired.
    static var isProgrammaticEdit = false

    private static let pairs: [Character: Character] = [
        "(": ")",
        "[": "]",
        "{": "}",
        "\"": "\"",
        "'": "'"
    ]

    static func paragraphStyle(font: NSFont, tabWidth: Int, lineBreakMode: NSLineBreakMode) -> NSMutableParagraphStyle {
        let charWidth = (" " as NSString).size(withAttributes: [.font: font]).width
        let paragraph = NSMutableParagraphStyle()
        paragraph.defaultTabInterval = charWidth * CGFloat(max(1, tabWidth))
        paragraph.tabStops = []
        paragraph.lineBreakMode = lineBreakMode
        return paragraph
    }

    /// One attribute run for a large plain-text document. Wrap stays
    /// `.byCharWrapping` so the text container width, not a later full-document
    /// attribute write, turns wrapping on and off.
    static func largeDocumentAttributes(font: NSFont, textColor: NSColor, tabWidth: Int) -> [NSAttributedString.Key: Any] {
        [
            .font: font,
            .foregroundColor: textColor,
            .paragraphStyle: paragraphStyle(font: font, tabWidth: tabWidth, lineBreakMode: .byCharWrapping)
        ]
    }

    static func storageUses(font: NSFont, in textView: NSTextView) -> Bool {
        storageAttribute(.font, equals: font, in: textView)
    }

    static func storageUses(color: NSColor, in textView: NSTextView) -> Bool {
        storageAttribute(.foregroundColor, equals: color, in: textView)
    }

    static func applyTabWidth(to textView: NSTextView, font: NSFont, tabWidth: Int, wordWrap: Bool) {
        let isLarge = (textView.textStorage?.length ?? 0) > LargeFileSupport.largeDocumentThreshold
        // Large documents keep the paragraph style from insertion. Rewriting it
        // walks the whole file whenever preferences are applied.
        let mode: NSLineBreakMode = (wordWrap || isLarge) ? .byCharWrapping : .byClipping
        let paragraph = paragraphStyle(font: font, tabWidth: tabWidth, lineBreakMode: mode)

        if !isLarge {
            textView.font = font
        }
        textView.defaultParagraphStyle = paragraph
        var typing = textView.typingAttributes
        typing[.font] = font
        typing[.paragraphStyle] = paragraph
        textView.typingAttributes = typing

        if let storage = textView.textStorage, storage.length > 0, !isLarge {
            storage.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: storage.length))
        }
    }

    private static func storageAttribute(_ key: NSAttributedString.Key, equals expected: NSObject, in textView: NSTextView) -> Bool {
        guard let storage = textView.textStorage, storage.length > 0 else { return true }
        var range = NSRange()
        let value = storage.attribute(key, at: 0, effectiveRange: &range) as? NSObject
        return range.length == storage.length && value == expected
    }

    static func configureInvisibles(on textView: NSTextView, show: Bool) {
        textView.layoutManager?.showsInvisibleCharacters = show
    }

    static func insertTab(in textView: NSTextView) {
        let prefs = EditorPreferences.shared
        let range = textView.selectedRange()

        if range.length > 0 {
            let spaces = String(repeating: " ", count: prefs.tabWidth)
            textView.insertText(spaces, replacementRange: range)
            return
        }

        let text = textView.string as NSString
        let lineRange = text.lineRange(for: NSRange(location: range.location, length: 0))
        let column = range.location - lineRange.location
        let remainder = column % prefs.tabWidth
        let spacesToNextStop = remainder == 0 ? prefs.tabWidth : (prefs.tabWidth - remainder)
        textView.insertText(String(repeating: " ", count: spacesToNextStop), replacementRange: range)
    }

    static func insertBacktab(in textView: NSTextView) {
        let prefs = EditorPreferences.shared
        let range = textView.selectedRange()
        let text = textView.string as NSString

        if range.length > 0 {
            dedentLines(in: textView, range: range, tabWidth: prefs.tabWidth)
            return
        }

        guard range.location > 0 else { return }
        let lineRange = text.lineRange(for: NSRange(location: range.location, length: 0))
        let column = range.location - lineRange.location
        guard column > 0 else { return }

        var removeCount = column % prefs.tabWidth
        if removeCount == 0 { removeCount = prefs.tabWidth }
        removeCount = min(removeCount, column)

        let slice = text.substring(with: NSRange(location: range.location - removeCount, length: removeCount))
        guard slice.unicodeScalars.allSatisfy({ $0 == " " }) else { return }

        textView.insertText("", replacementRange: NSRange(location: range.location - removeCount, length: removeCount))
    }

    static func insertNewlineWithAutoIndent(in textView: NSTextView, lineEnding: LineEnding) {
        let prefs = EditorPreferences.shared
        let range = textView.selectedRange()
        let text = textView.string as NSString
        let lineRange = text.lineRange(for: NSRange(location: range.location, length: 0))
        let line = text.substring(with: lineRange)
        let indent = String(line.prefix(while: { $0 == " " || $0 == "\t" }))

        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        var extraIndent = ""
        if trimmed.hasSuffix("{") || trimmed.hasSuffix("(") || trimmed.hasSuffix("[") || trimmed.hasSuffix(":") {
            extraIndent = String(repeating: " ", count: prefs.tabWidth)
        }

        textView.insertText(lineEnding.separator + indent + extraIndent, replacementRange: range)
    }

    static func shouldHandlePairing(_ replacement: String) -> Bool {
        guard replacement.count == 1, let char = replacement.first else { return false }
        return pairs.keys.contains(char) || pairs.values.contains(char)
    }

    static func handlePairing(_ replacement: String, in textView: NSTextView, range: NSRange) -> Bool {
        guard replacement.count == 1, let char = replacement.first else { return true }
        let text = textView.string as NSString

        if let close = pairs[char] {
            if char == close {
                if range.location < text.length,
                   UnicodeScalar(text.character(at: range.location))?.description == String(close) {
                    textView.setSelectedRange(NSRange(location: range.location + 1, length: 0))
                    return false
                }
                if range.length == 0 {
                    textView.insertText(String(char) + String(close), replacementRange: range)
                    textView.setSelectedRange(NSRange(location: range.location + 1, length: 0))
                    return false
                }
            } else if range.length == 0 {
                textView.insertText(String(char) + String(close), replacementRange: range)
                textView.setSelectedRange(NSRange(location: range.location + 1, length: 0))
                return false
            }
            return true
        }

        if pairs.values.contains(char), range.length == 0, range.location < text.length,
           UnicodeScalar(text.character(at: range.location))?.description == String(char) {
            textView.setSelectedRange(NSRange(location: range.location + 1, length: 0))
            return false
        }

        return true
    }

    private static func dedentLines(in textView: NSTextView, range: NSRange, tabWidth: Int) {
        let text = textView.string as NSString
        let lineRange = text.paragraphRange(for: range)
        var removeRanges: [NSRange] = []

        var index = lineRange.location
        let end = NSMaxRange(lineRange)
        while index < end {
            let paraRange = text.paragraphRange(for: NSRange(location: index, length: 0))
            guard paraRange.length > 0 else { break }

            let prefix = text.substring(with: NSRange(location: paraRange.location, length: min(paraRange.length, tabWidth)))
            let removable = min(prefix.prefix(while: { $0 == " " }).count, tabWidth)
            if removable > 0 {
                removeRanges.append(NSRange(location: paraRange.location, length: removable))
            }
            index = NSMaxRange(paraRange)
        }

        guard !removeRanges.isEmpty else { return }
        TextViewEdits.replaceMatches(in: textView, matches: removeRanges, with: "")
    }
}