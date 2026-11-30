import AppKit

enum PlainTextMarkerStyle {
    case bold
    case italic
    case strikethrough
    case underline
}

/// Plain-text Bold, Italic, Underline, and Strikethrough.
/// Markers are stored in the document, so the file stays plain text.
/// Bold is `**`, italic is `*`, strikethrough is `~~`, and underline is `<u>…</u>`.
/// A `*` run is italic only when its length is odd, so `**` stays bold.
enum PlainTextMarkers {
    struct Edit {
        var range: NSRange
        var replacement: String
        var selection: NSRange
    }

    static func edit(in text: NSString, selection: NSRange, style: PlainTextMarkerStyle) -> Edit {
        edit(in: text, selection: normalize(selection, in: text), style: style, findSpan: true)
    }

    static func apply(_ style: PlainTextMarkerStyle, in textView: NSTextView) {
        let text = textView.string as NSString
        let edit = edit(in: text, selection: textView.selectedRange(), style: style)
        textView.window?.makeFirstResponder(textView)
        textView.insertText(edit.replacement, replacementRange: edit.range)
        textView.setSelectedRange(edit.selection)
        textView.scrollRangeToVisible(edit.selection)
    }

    private static func edit(
        in text: NSString,
        selection: NSRange,
        style: PlainTextMarkerStyle,
        findSpan: Bool
    ) -> Edit {
        let start = selection.location
        let end = selection.location + selection.length

        if selection.length == 0, findSpan {
            if let adjacent = adjacentUnwrap(text, start: start, end: end, style: style) {
                return adjacent
            }
            let bounds = lineBounds(text, start)
            if let span = enclosingSpan(text, caret: start, lineStart: bounds.0, lineEnd: bounds.1, style: style) {
                return edit(for: span, in: text)
            }
            let word = wordRange(text, caret: start, lineStart: bounds.0, lineEnd: bounds.1)
            if word.length > 0 {
                return edit(in: text, selection: word, style: style, findSpan: false)
            }
            return wrap(text, range: selection, style: style)
        }

        if let adjacent = adjacentUnwrap(text, start: start, end: end, style: style) {
            return adjacent
        }
        if let enclosed = insideUnwrap(text, start: start, end: end, style: style) {
            return enclosed
        }
        return wrap(text, range: selection, style: style)
    }

    private static func wrap(_ text: NSString, range: NSRange, style: PlainTextMarkerStyle) -> Edit {
        let (open, close) = markers(for: style)
        let selected = range.length == 0 ? "" : text.substring(with: range)
        let openLength = (open as NSString).length
        return Edit(
            range: range,
            replacement: open + selected + close,
            selection: NSRange(location: range.location + openLength, length: (selected as NSString).length)
        )
    }

    private static func markers(for style: PlainTextMarkerStyle) -> (String, String) {
        switch style {
        case .bold: return ("**", "**")
        case .italic: return ("*", "*")
        case .strikethrough: return ("~~", "~~")
        case .underline: return ("<u>", "</u>")
        }
    }

    private static func adjacentUnwrap(_ text: NSString, start: Int, end: Int, style: PlainTextMarkerStyle) -> Edit? {
        switch style {
        case .underline:
            guard start >= 3, end + 4 <= text.length else { return nil }
            guard slice(text, start - 3, 3) == "<u>", slice(text, end, 4) == "</u>" else { return nil }
            let inner = slice(text, start, end - start)
            return Edit(
                range: NSRange(location: start - 3, length: (end - start) + 7),
                replacement: inner,
                selection: NSRange(location: start - 3, length: (inner as NSString).length)
            )
        case .bold:
            return adjacentRepeated(text, start: start, end: end, marker: star, unit: 2, oddOnly: false)
        case .italic:
            return adjacentRepeated(text, start: start, end: end, marker: star, unit: 1, oddOnly: true)
        case .strikethrough:
            return adjacentRepeated(text, start: start, end: end, marker: tilde, unit: 2, oddOnly: false)
        }
    }

    private static func adjacentRepeated(
        _ text: NSString,
        start: Int,
        end: Int,
        marker: unichar,
        unit: Int,
        oddOnly: Bool
    ) -> Edit? {
        let left = runBefore(text, start, marker)
        let right = runAfter(text, end, marker)
        guard left >= unit, right >= unit else { return nil }
        if oddOnly, left % 2 == 0 || right % 2 == 0 { return nil }
        let inner = slice(text, start, end - start)
        return Edit(
            range: NSRange(location: start - unit, length: (end - start) + unit * 2),
            replacement: inner,
            selection: NSRange(location: start - unit, length: (inner as NSString).length)
        )
    }

    private static func insideUnwrap(_ text: NSString, start: Int, end: Int, style: PlainTextMarkerStyle) -> Edit? {
        switch style {
        case .underline:
            guard end - start >= 7 else { return nil }
            guard slice(text, start, 3) == "<u>", slice(text, end - 4, 4) == "</u>" else { return nil }
            let innerLength = (end - start) - 7
            let inner = slice(text, start + 3, innerLength)
            return Edit(
                range: NSRange(location: start, length: end - start),
                replacement: inner,
                selection: NSRange(location: start, length: (inner as NSString).length)
            )
        case .bold:
            return insideRepeated(text, start: start, end: end, marker: star, unit: 2, oddOnly: false)
        case .italic:
            return insideRepeated(text, start: start, end: end, marker: star, unit: 1, oddOnly: true)
        case .strikethrough:
            return insideRepeated(text, start: start, end: end, marker: tilde, unit: 2, oddOnly: false)
        }
    }

    private static func insideRepeated(
        _ text: NSString,
        start: Int,
        end: Int,
        marker: unichar,
        unit: Int,
        oddOnly: Bool
    ) -> Edit? {
        let length = end - start
        guard length >= unit * 2 else { return nil }
        let lead = min(runAfter(text, start, marker), length)
        let trail = min(runBefore(text, end, marker), length)
        if lead + trail > length {
            guard !oddOnly, length == unit * 2, lead == length else { return nil }
            return Edit(
                range: NSRange(location: start, length: length),
                replacement: "",
                selection: NSRange(location: start, length: 0)
            )
        }
        guard lead >= unit, trail >= unit else { return nil }
        if oddOnly, lead % 2 == 0 || trail % 2 == 0 { return nil }
        let innerLength = length - unit * 2
        let inner = slice(text, start + unit, innerLength)
        return Edit(
            range: NSRange(location: start, length: length),
            replacement: inner,
            selection: NSRange(location: start, length: (inner as NSString).length)
        )
    }

    private struct Span {
        var openStart: Int
        var openEnd: Int
        var closeStart: Int
        var closeEnd: Int
    }

    private static func edit(for span: Span, in text: NSString) -> Edit {
        let inner = slice(text, span.openEnd, span.closeStart - span.openEnd)
        return Edit(
            range: NSRange(location: span.openStart, length: span.closeEnd - span.openStart),
            replacement: inner,
            selection: NSRange(location: span.openStart, length: (inner as NSString).length)
        )
    }

    private static func enclosingSpan(
        _ text: NSString,
        caret: Int,
        lineStart: Int,
        lineEnd: Int,
        style: PlainTextMarkerStyle
    ) -> Span? {
        let spans: [Span]
        switch style {
        case .bold:
            spans = repeatedSpans(text, lineStart: lineStart, lineEnd: lineEnd, marker: star, allowSingle: true)
                .filter { $0.unit == 2 }
                .map(\.span)
        case .italic:
            spans = repeatedSpans(text, lineStart: lineStart, lineEnd: lineEnd, marker: star, allowSingle: true)
                .filter { $0.unit == 1 }
                .map(\.span)
        case .strikethrough:
            spans = repeatedSpans(text, lineStart: lineStart, lineEnd: lineEnd, marker: tilde, allowSingle: false)
                .map(\.span)
        case .underline:
            spans = underlineSpans(text, lineStart: lineStart, lineEnd: lineEnd)
        }
        return spans
            .filter { $0.openEnd <= caret && caret <= $0.closeStart }
            .min { lhs, rhs in
                let left = lhs.closeStart - lhs.openEnd
                let right = rhs.closeStart - rhs.openEnd
                if left != right { return left < right }
                return lhs.openEnd > rhs.openEnd
            }
    }

    private struct MarkedSpan {
        var unit: Int
        var span: Span
    }

    private final class DelimiterRun {
        let start: Int
        let length: Int
        var remaining: Int
        let canOpen: Bool
        let canClose: Bool
        init(start: Int, length: Int, canOpen: Bool, canClose: Bool) {
            self.start = start
            self.length = length
            self.remaining = length
            self.canOpen = canOpen
            self.canClose = canClose
        }
    }

    /// Pair delimiter runs on one line. Two characters are bold or strikethrough.
    /// One `*` is italic, and it is matched after bold so the stars nearest the
    /// words are the later style.
    private static func repeatedSpans(
        _ text: NSString,
        lineStart: Int,
        lineEnd: Int,
        marker: unichar,
        allowSingle: Bool
    ) -> [MarkedSpan] {
        let runs = delimiterRuns(text, lineStart: lineStart, lineEnd: lineEnd, marker: marker)
        var spans: [MarkedSpan] = []
        var stack: [Int] = []

        for index in runs.indices {
            let run = runs[index]
            if run.canClose {
                while run.remaining > 0 && !stack.isEmpty {
                    var openerIndex = stack.count - 1
                    while openerIndex >= 0 {
                        let candidate = runs[stack[openerIndex]]
                        if candidate.remaining > 0 && candidate.canOpen { break }
                        openerIndex -= 1
                    }
                    if openerIndex < 0 { break }

                    let opener = runs[stack[openerIndex]]
                    let unit: Int
                    if opener.remaining >= 2 && run.remaining >= 2 {
                        unit = 2
                    } else if allowSingle && opener.remaining >= 1 && run.remaining >= 1 {
                        unit = 1
                    } else {
                        stack.remove(at: openerIndex)
                        continue
                    }

                    let openStart = opener.start + opener.remaining - unit
                    opener.remaining -= unit
                    let closeStart = run.start + (run.length - run.remaining)
                    run.remaining -= unit
                    spans.append(MarkedSpan(
                        unit: unit,
                        span: Span(
                            openStart: openStart,
                            openEnd: openStart + unit,
                            closeStart: closeStart,
                            closeEnd: closeStart + unit
                        )
                    ))

                    if openerIndex + 1 < stack.count {
                        stack.removeSubrange((openerIndex + 1)...)
                    }
                    if opener.remaining == 0 {
                        stack.remove(at: openerIndex)
                    }
                }
            }
            if run.canOpen && run.remaining > 0 {
                stack.append(index)
            }
        }
        return spans
    }

    private static func delimiterRuns(
        _ text: NSString,
        lineStart: Int,
        lineEnd: Int,
        marker: unichar
    ) -> [DelimiterRun] {
        var runs: [DelimiterRun] = []
        var index = lineStart
        while index < lineEnd {
            guard text.character(at: index) == marker else {
                index += 1
                continue
            }
            let start = index
            while index < lineEnd && text.character(at: index) == marker {
                index += 1
            }
            let followedBySpace = isWhitespace(text, at: index, lineStart: lineStart, lineEnd: lineEnd)
            let precededBySpace = isWhitespace(text, before: start, lineStart: lineStart, lineEnd: lineEnd)
            let followedByPunct = !followedBySpace && isPunctuation(text, at: index, lineStart: lineStart, lineEnd: lineEnd)
            let precededByPunct = !precededBySpace && isPunctuation(text, before: start, lineStart: lineStart, lineEnd: lineEnd)
            let canOpen = !followedBySpace && (!followedByPunct || precededBySpace || precededByPunct)
            let canClose = !precededBySpace && (!precededByPunct || followedBySpace || followedByPunct)
            if canOpen || canClose {
                runs.append(DelimiterRun(start: start, length: index - start, canOpen: canOpen, canClose: canClose))
            }
        }
        return runs
    }

    private static func underlineSpans(_ text: NSString, lineStart: Int, lineEnd: Int) -> [Span] {
        var spans: [Span] = []
        var opens: [Int] = []
        var index = lineStart
        while index < lineEnd {
            if sliceEquals(text, index, lineEnd, "<u>") {
                opens.append(index)
                index += 3
            } else if sliceEquals(text, index, lineEnd, "</u>"), let open = opens.popLast() {
                spans.append(Span(openStart: open, openEnd: open + 3, closeStart: index, closeEnd: index + 4))
                index += 4
            } else {
                index += 1
            }
        }
        return spans
    }

    private static func wordRange(_ text: NSString, caret: Int, lineStart: Int, lineEnd: Int) -> NSRange {
        var start = caret
        var end = caret
        while start > lineStart {
            guard let scalar = scalarEnding(text, at: start), isWord(scalar.value), start - scalar.length >= lineStart else { break }
            start -= scalar.length
        }
        while end < lineEnd {
            guard let scalar = scalarStarting(text, at: end), isWord(scalar.value), end + scalar.length <= lineEnd else { break }
            end += scalar.length
        }
        return NSRange(location: start, length: end - start)
    }

    private struct DecodedScalar {
        var value: Unicode.Scalar
        var length: Int
    }

    private static func scalarStarting(_ text: NSString, at index: Int) -> DecodedScalar? {
        guard index >= 0, index < text.length else { return nil }
        let unit = text.character(at: index)
        if UTF16.isLeadSurrogate(unit), index + 1 < text.length {
            let next = text.character(at: index + 1)
            if UTF16.isTrailSurrogate(next), let scalar = Unicode.Scalar(utf16: unit, next) {
                return DecodedScalar(value: scalar, length: 2)
            }
        }
        if UTF16.isTrailSurrogate(unit) { return nil }
        guard let scalar = Unicode.Scalar(unit) else { return nil }
        return DecodedScalar(value: scalar, length: 1)
    }

    private static func scalarEnding(_ text: NSString, at index: Int) -> DecodedScalar? {
        guard index > 0, index <= text.length else { return nil }
        let unit = text.character(at: index - 1)
        if UTF16.isTrailSurrogate(unit), index - 2 >= 0 {
            let previous = text.character(at: index - 2)
            if UTF16.isLeadSurrogate(previous), let scalar = Unicode.Scalar(utf16: previous, unit) {
                return DecodedScalar(value: scalar, length: 2)
            }
        }
        if UTF16.isLeadSurrogate(unit) { return nil }
        guard let scalar = Unicode.Scalar(unit) else { return nil }
        return DecodedScalar(value: scalar, length: 1)
    }

    private static func isWord(_ scalar: Unicode.Scalar) -> Bool {
        scalar == "_" || scalar == "'" || CharacterSet.letters.contains(scalar) || CharacterSet.decimalDigits.contains(scalar)
    }

    private static func isWhitespace(_ text: NSString, at index: Int, lineStart: Int, lineEnd: Int) -> Bool {
        guard index >= lineStart, index < lineEnd, let scalar = scalarStarting(text, at: index) else { return true }
        return CharacterSet.whitespacesAndNewlines.contains(scalar.value)
    }

    private static func isWhitespace(_ text: NSString, before index: Int, lineStart: Int, lineEnd: Int) -> Bool {
        guard index > lineStart, index <= lineEnd, let scalar = scalarEnding(text, at: index) else { return true }
        return CharacterSet.whitespacesAndNewlines.contains(scalar.value)
    }

    private static func isPunctuation(_ text: NSString, at index: Int, lineStart: Int, lineEnd: Int) -> Bool {
        guard index >= lineStart, index < lineEnd, let scalar = scalarStarting(text, at: index) else { return false }
        return isPunctuation(scalar.value)
    }

    private static func isPunctuation(_ text: NSString, before index: Int, lineStart: Int, lineEnd: Int) -> Bool {
        guard index > lineStart, index <= lineEnd, let scalar = scalarEnding(text, at: index) else { return false }
        return isPunctuation(scalar.value)
    }

    private static func isPunctuation(_ scalar: Unicode.Scalar) -> Bool {
        let value = scalar.value
        if value <= 0x7F {
            return (0x21...0x2F).contains(value) || (0x3A...0x40).contains(value)
                || (0x5B...0x60).contains(value) || (0x7B...0x7E).contains(value)
        }
        return CharacterSet.punctuationCharacters.contains(scalar)
    }

    private static func lineBounds(_ text: NSString, _ index: Int) -> (Int, Int) {
        var start = min(max(index, 0), text.length)
        while start > 0 {
            let unit = text.character(at: start - 1)
            if unit == 0x0A || unit == 0x0D { break }
            start -= 1
        }
        var end = min(max(index, 0), text.length)
        while end < text.length {
            let unit = text.character(at: end)
            if unit == 0x0A || unit == 0x0D { break }
            end += 1
        }
        return (start, end)
    }

    /// A caret between CR and LF would split the pair. Move it to the next line.
    private static func normalize(_ selection: NSRange, in text: NSString) -> NSRange {
        var start = selection.location
        var length = selection.length
        if start < 0 { start = 0 }
        if start > text.length { start = text.length }
        if length < 0 { length = 0 }
        if start + length > text.length { length = text.length - start }

        if length == 0 {
            if splitsCarriageReturn(text, at: start) { start += 1 }
        } else if splitsCarriageReturn(text, at: start) {
            start += 1
            length -= 1
        }
        let end = start + length
        if length > 0, splitsCarriageReturn(text, at: end) {
            length += 1
        }
        return NSRange(location: start, length: length)
    }

    private static func splitsCarriageReturn(_ text: NSString, at index: Int) -> Bool {
        index > 0 && index < text.length
            && text.character(at: index - 1) == 0x0D
            && text.character(at: index) == 0x0A
    }

    private static func runBefore(_ text: NSString, _ index: Int, _ marker: unichar) -> Int {
        var count = 0
        var cursor = index
        while cursor > 0 && text.character(at: cursor - 1) == marker {
            cursor -= 1
            count += 1
        }
        return count
    }

    private static func runAfter(_ text: NSString, _ index: Int, _ marker: unichar) -> Int {
        var count = 0
        var cursor = index
        while cursor < text.length && text.character(at: cursor) == marker {
            cursor += 1
            count += 1
        }
        return count
    }

    private static func slice(_ text: NSString, _ start: Int, _ length: Int) -> String {
        guard length > 0, start >= 0, start + length <= text.length else { return "" }
        return text.substring(with: NSRange(location: start, length: length))
    }

    private static func sliceEquals(_ text: NSString, _ start: Int, _ limit: Int, _ token: String) -> Bool {
        let length = (token as NSString).length
        guard start >= 0, start + length <= limit, start + length <= text.length else { return false }
        return text.substring(with: NSRange(location: start, length: length)) == token
    }

    private static let star: unichar = 0x2A
    private static let tilde: unichar = 0x7E
}

private extension Unicode.Scalar {
    init?(utf16 lead: unichar, _ trail: unichar) {
        let value = (UInt32(lead - 0xD800) << 10) + UInt32(trail - 0xDC00) + 0x10000
        self.init(value)
    }
}
