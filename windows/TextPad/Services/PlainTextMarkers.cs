using System.Globalization;
using System.Text;

namespace TextPad.Services;

public enum PlainTextMarkerStyle
{
    Bold,
    Italic,
    Strikethrough,
    Underline
}

public readonly record struct PlainTextMarkerEdit(
    int Start,
    int Length,
    string Replacement,
    int SelectionStart,
    int SelectionLength);

/// <summary>
/// Plain-text Bold, Italic, Underline, and Strikethrough.
/// Markers stay in the document, so the file stays plain text.
/// Bold is **, italic is *, strikethrough is ~~, and underline is &lt;u&gt;…&lt;/u&gt;.
/// A * run is italic only when its length is odd, so ** stays bold.
/// </summary>
public static class PlainTextMarkers
{
    public static PlainTextMarkerEdit Edit(string? text, int selectionStart, int selectionLength, PlainTextMarkerStyle style)
    {
        var source = text ?? string.Empty;
        var selection = Normalize(source, selectionStart, selectionLength);
        return Edit(source, selection.Start, selection.Length, style, findSpan: true);
    }

    private static PlainTextMarkerEdit Edit(string text, int start, int length, PlainTextMarkerStyle style, bool findSpan)
    {
        var end = start + length;
        if (length == 0 && findSpan)
        {
            var adjacent = AdjacentUnwrap(text, start, end, style);
            if (adjacent is not null)
                return adjacent.Value;

            var (lineStart, lineEnd) = LineBounds(text, start);
            var span = EnclosingSpan(text, start, lineStart, lineEnd, style);
            if (span is not null)
                return EditForSpan(text, span.Value);

            var word = WordRange(text, start, lineStart, lineEnd);
            if (word.Length > 0)
                return Edit(text, word.Start, word.Length, style, findSpan: false);

            return Wrap(text, start, length, style);
        }

        var outside = AdjacentUnwrap(text, start, end, style);
        if (outside is not null)
            return outside.Value;

        var inside = InsideUnwrap(text, start, end, style);
        if (inside is not null)
            return inside.Value;

        return Wrap(text, start, length, style);
    }

    private static PlainTextMarkerEdit Wrap(string text, int start, int length, PlainTextMarkerStyle style)
    {
        var (open, close) = Markers(style);
        var selected = length == 0 ? string.Empty : text.Substring(start, length);
        return new PlainTextMarkerEdit(start, length, open + selected + close, start + open.Length, selected.Length);
    }

    private static (string Open, string Close) Markers(PlainTextMarkerStyle style) => style switch
    {
        PlainTextMarkerStyle.Bold => ("**", "**"),
        PlainTextMarkerStyle.Italic => ("*", "*"),
        PlainTextMarkerStyle.Strikethrough => ("~~", "~~"),
        _ => ("<u>", "</u>")
    };

    private static PlainTextMarkerEdit? AdjacentUnwrap(string text, int start, int end, PlainTextMarkerStyle style)
    {
        switch (style)
        {
            case PlainTextMarkerStyle.Underline:
                if (start < 3 || end + 4 > text.Length)
                    return null;
                if (Slice(text, start - 3, 3) != "<u>" || Slice(text, end, 4) != "</u>")
                    return null;
                var inner = Slice(text, start, end - start);
                return new PlainTextMarkerEdit(start - 3, (end - start) + 7, inner, start - 3, inner.Length);
            case PlainTextMarkerStyle.Bold:
                return AdjacentRepeated(text, start, end, '*', 2, oddOnly: false);
            case PlainTextMarkerStyle.Italic:
                return AdjacentRepeated(text, start, end, '*', 1, oddOnly: true);
            default:
                return AdjacentRepeated(text, start, end, '~', 2, oddOnly: false);
        }
    }

    private static PlainTextMarkerEdit? AdjacentRepeated(string text, int start, int end, char marker, int unit, bool oddOnly)
    {
        var left = RunBefore(text, start, marker);
        var right = RunAfter(text, end, marker);
        if (left < unit || right < unit)
            return null;
        if (oddOnly && (left % 2 == 0 || right % 2 == 0))
            return null;
        var inner = Slice(text, start, end - start);
        return new PlainTextMarkerEdit(start - unit, (end - start) + unit * 2, inner, start - unit, inner.Length);
    }

    private static PlainTextMarkerEdit? InsideUnwrap(string text, int start, int end, PlainTextMarkerStyle style)
    {
        switch (style)
        {
            case PlainTextMarkerStyle.Underline:
                if (end - start < 7)
                    return null;
                if (Slice(text, start, 3) != "<u>" || Slice(text, end - 4, 4) != "</u>")
                    return null;
                var innerLength = (end - start) - 7;
                var inner = Slice(text, start + 3, innerLength);
                return new PlainTextMarkerEdit(start, end - start, inner, start, inner.Length);
            case PlainTextMarkerStyle.Bold:
                return InsideRepeated(text, start, end, '*', 2, oddOnly: false);
            case PlainTextMarkerStyle.Italic:
                return InsideRepeated(text, start, end, '*', 1, oddOnly: true);
            default:
                return InsideRepeated(text, start, end, '~', 2, oddOnly: false);
        }
    }

    private static PlainTextMarkerEdit? InsideRepeated(string text, int start, int end, char marker, int unit, bool oddOnly)
    {
        var length = end - start;
        if (length < unit * 2)
            return null;
        var lead = Math.Min(RunAfter(text, start, marker), length);
        var trail = Math.Min(RunBefore(text, end, marker), length);
        if (lead + trail > length)
        {
            if (oddOnly || length != unit * 2 || lead != length)
                return null;
            return new PlainTextMarkerEdit(start, length, string.Empty, start, 0);
        }

        if (lead < unit || trail < unit)
            return null;
        if (oddOnly && (lead % 2 == 0 || trail % 2 == 0))
            return null;
        var innerLength = length - unit * 2;
        var inner = Slice(text, start + unit, innerLength);
        return new PlainTextMarkerEdit(start, length, inner, start, inner.Length);
    }

    private readonly record struct Span(int OpenStart, int OpenEnd, int CloseStart, int CloseEnd);

    private static PlainTextMarkerEdit EditForSpan(string text, Span span)
    {
        var inner = Slice(text, span.OpenEnd, span.CloseStart - span.OpenEnd);
        return new PlainTextMarkerEdit(
            span.OpenStart,
            span.CloseEnd - span.OpenStart,
            inner,
            span.OpenStart,
            inner.Length);
    }

    private static Span? EnclosingSpan(string text, int caret, int lineStart, int lineEnd, PlainTextMarkerStyle style)
    {
        IEnumerable<Span> spans = style switch
        {
            PlainTextMarkerStyle.Bold => RepeatedSpans(text, lineStart, lineEnd, '*', allowSingle: true)
                .Where(item => item.Unit == 2).Select(item => item.Span),
            PlainTextMarkerStyle.Italic => RepeatedSpans(text, lineStart, lineEnd, '*', allowSingle: true)
                .Where(item => item.Unit == 1).Select(item => item.Span),
            PlainTextMarkerStyle.Strikethrough => RepeatedSpans(text, lineStart, lineEnd, '~', allowSingle: false)
                .Select(item => item.Span),
            _ => UnderlineSpans(text, lineStart, lineEnd)
        };

        Span? best = null;
        var bestInterior = int.MaxValue;
        var bestOpen = -1;
        foreach (var span in spans)
        {
            if (span.OpenEnd > caret || caret > span.CloseStart)
                continue;
            var interior = span.CloseStart - span.OpenEnd;
            if (best is null || interior < bestInterior || (interior == bestInterior && span.OpenEnd > bestOpen))
            {
                best = span;
                bestInterior = interior;
                bestOpen = span.OpenEnd;
            }
        }

        return best;
    }

    private readonly record struct MarkedSpan(int Unit, Span Span);

    private sealed class DelimiterRun
    {
        public DelimiterRun(int start, int length, bool canOpen, bool canClose)
        {
            Start = start;
            Length = length;
            Remaining = length;
            CanOpen = canOpen;
            CanClose = canClose;
        }

        public int Start { get; }
        public int Length { get; }
        public int Remaining { get; set; }
        public bool CanOpen { get; }
        public bool CanClose { get; }
    }

    private static List<MarkedSpan> RepeatedSpans(string text, int lineStart, int lineEnd, char marker, bool allowSingle)
    {
        var runs = DelimiterRuns(text, lineStart, lineEnd, marker);
        var spans = new List<MarkedSpan>();
        var stack = new List<int>();

        for (var index = 0; index < runs.Count; index++)
        {
            var run = runs[index];
            if (run.CanClose)
            {
                while (run.Remaining > 0 && stack.Count > 0)
                {
                    var openerIndex = stack.Count - 1;
                    while (openerIndex >= 0)
                    {
                        var candidate = runs[stack[openerIndex]];
                        if (candidate.Remaining > 0 && candidate.CanOpen)
                            break;
                        openerIndex--;
                    }

                    if (openerIndex < 0)
                        break;

                    var opener = runs[stack[openerIndex]];
                    int unit;
                    if (opener.Remaining >= 2 && run.Remaining >= 2)
                        unit = 2;
                    else if (allowSingle && opener.Remaining >= 1 && run.Remaining >= 1)
                        unit = 1;
                    else
                    {
                        stack.RemoveAt(openerIndex);
                        continue;
                    }

                    var openStart = opener.Start + opener.Remaining - unit;
                    opener.Remaining -= unit;
                    var closeStart = run.Start + (run.Length - run.Remaining);
                    run.Remaining -= unit;
                    spans.Add(new MarkedSpan(unit, new Span(openStart, openStart + unit, closeStart, closeStart + unit)));

                    if (openerIndex + 1 < stack.Count)
                        stack.RemoveRange(openerIndex + 1, stack.Count - (openerIndex + 1));
                    if (opener.Remaining == 0)
                        stack.RemoveAt(openerIndex);
                }
            }

            if (run.CanOpen && run.Remaining > 0)
                stack.Add(index);
        }

        return spans;
    }

    private static List<DelimiterRun> DelimiterRuns(string text, int lineStart, int lineEnd, char marker)
    {
        var runs = new List<DelimiterRun>();
        var index = lineStart;
        while (index < lineEnd)
        {
            if (text[index] != marker)
            {
                index++;
                continue;
            }

            var start = index;
            while (index < lineEnd && text[index] == marker)
                index++;

            var followedBySpace = IsWhitespace(text, index, lineStart, lineEnd, before: false);
            var precededBySpace = IsWhitespace(text, start, lineStart, lineEnd, before: true);
            var followedByPunct = !followedBySpace && IsPunctuation(text, index, lineStart, lineEnd, before: false);
            var precededByPunct = !precededBySpace && IsPunctuation(text, start, lineStart, lineEnd, before: true);
            var canOpen = !followedBySpace && (!followedByPunct || precededBySpace || precededByPunct);
            var canClose = !precededBySpace && (!precededByPunct || followedBySpace || followedByPunct);
            if (canOpen || canClose)
                runs.Add(new DelimiterRun(start, index - start, canOpen, canClose));
        }

        return runs;
    }

    private static List<Span> UnderlineSpans(string text, int lineStart, int lineEnd)
    {
        var spans = new List<Span>();
        var opens = new List<int>();
        var index = lineStart;
        while (index < lineEnd)
        {
            if (SliceEquals(text, index, lineEnd, "<u>"))
            {
                opens.Add(index);
                index += 3;
            }
            else if (SliceEquals(text, index, lineEnd, "</u>") && opens.Count > 0)
            {
                var open = opens[^1];
                opens.RemoveAt(opens.Count - 1);
                spans.Add(new Span(open, open + 3, index, index + 4));
                index += 4;
            }
            else
            {
                index++;
            }
        }

        return spans;
    }

    private readonly record struct Range(int Start, int Length);

    private static Range WordRange(string text, int caret, int lineStart, int lineEnd)
    {
        var start = caret;
        var end = caret;
        while (start > lineStart)
        {
            var scalar = ScalarEnding(text, start);
            if (scalar is null || !IsWord(scalar.Value.Scalar) || start - scalar.Value.Length < lineStart)
                break;
            start -= scalar.Value.Length;
        }

        while (end < lineEnd)
        {
            var scalar = ScalarStarting(text, end);
            if (scalar is null || !IsWord(scalar.Value.Scalar) || end + scalar.Value.Length > lineEnd)
                break;
            end += scalar.Value.Length;
        }

        return new Range(start, end - start);
    }

    private readonly record struct Decoded(Rune Scalar, int Length);

    private static Decoded? ScalarStarting(string text, int index)
    {
        if (index < 0 || index >= text.Length)
            return null;
        if (char.IsHighSurrogate(text[index]) && index + 1 < text.Length && char.IsLowSurrogate(text[index + 1]))
            return new Decoded(new Rune(text[index], text[index + 1]), 2);
        if (char.IsLowSurrogate(text[index]))
            return null;
        return new Decoded(new Rune(text[index]), 1);
    }

    private static Decoded? ScalarEnding(string text, int index)
    {
        if (index <= 0 || index > text.Length)
            return null;
        if (char.IsLowSurrogate(text[index - 1]) && index - 2 >= 0 && char.IsHighSurrogate(text[index - 2]))
            return new Decoded(new Rune(text[index - 2], text[index - 1]), 2);
        if (char.IsHighSurrogate(text[index - 1]))
            return null;
        return new Decoded(new Rune(text[index - 1]), 1);
    }

    private static bool IsWord(Rune scalar) =>
        scalar.Value == '_' || scalar.Value == '\'' || Rune.IsLetter(scalar) || Rune.IsDigit(scalar);

    private static bool IsWhitespace(string text, int index, int lineStart, int lineEnd, bool before)
    {
        if (before)
        {
            if (index <= lineStart || index > lineEnd)
                return true;
            var scalar = ScalarEnding(text, index);
            return scalar is null || Rune.IsWhiteSpace(scalar.Value.Scalar);
        }

        if (index < lineStart || index >= lineEnd)
            return true;
        var next = ScalarStarting(text, index);
        return next is null || Rune.IsWhiteSpace(next.Value.Scalar);
    }

    private static bool IsPunctuation(string text, int index, int lineStart, int lineEnd, bool before)
    {
        if (before)
        {
            if (index <= lineStart || index > lineEnd)
                return false;
            var scalar = ScalarEnding(text, index);
            return scalar is not null && IsPunctuation(scalar.Value.Scalar);
        }

        if (index < lineStart || index >= lineEnd)
            return false;
        var next = ScalarStarting(text, index);
        return next is not null && IsPunctuation(next.Value.Scalar);
    }

    private static bool IsPunctuation(Rune scalar)
    {
        var value = scalar.Value;
        if (value <= 0x7F)
        {
            return value is >= 0x21 and <= 0x2F
                or >= 0x3A and <= 0x40
                or >= 0x5B and <= 0x60
                or >= 0x7B and <= 0x7E;
        }

        return Rune.GetUnicodeCategory(scalar) is
            UnicodeCategory.ConnectorPunctuation or
            UnicodeCategory.DashPunctuation or
            UnicodeCategory.OpenPunctuation or
            UnicodeCategory.ClosePunctuation or
            UnicodeCategory.InitialQuotePunctuation or
            UnicodeCategory.FinalQuotePunctuation or
            UnicodeCategory.OtherPunctuation;
    }

    private static (int Start, int End) LineBounds(string text, int index)
    {
        var start = Math.Clamp(index, 0, text.Length);
        while (start > 0)
        {
            var unit = text[start - 1];
            if (unit is '\n' or '\r')
                break;
            start--;
        }

        var end = Math.Clamp(index, 0, text.Length);
        while (end < text.Length)
        {
            var unit = text[end];
            if (unit is '\n' or '\r')
                break;
            end++;
        }

        return (start, end);
    }

    private readonly record struct Selection(int Start, int Length);

    /// <summary>A caret between CR and LF would split the pair. Move it to the next line.</summary>
    private static Selection Normalize(string text, int selectionStart, int selectionLength)
    {
        var start = selectionStart;
        var length = selectionLength;
        if (start < 0)
            start = 0;
        if (start > text.Length)
            start = text.Length;
        if (length < 0)
            length = 0;
        if (start + length > text.Length)
            length = text.Length - start;

        if (length == 0)
        {
            if (SplitsCarriageReturn(text, start))
                start++;
        }
        else if (SplitsCarriageReturn(text, start))
        {
            start++;
            length--;
        }

        var end = start + length;
        if (length > 0 && SplitsCarriageReturn(text, end))
            length++;

        return new Selection(start, length);
    }

    private static bool SplitsCarriageReturn(string text, int index) =>
        index > 0 && index < text.Length && text[index - 1] == '\r' && text[index] == '\n';

    private static int RunBefore(string text, int index, char marker)
    {
        var count = 0;
        var cursor = index;
        while (cursor > 0 && text[cursor - 1] == marker)
        {
            cursor--;
            count++;
        }

        return count;
    }

    private static int RunAfter(string text, int index, char marker)
    {
        var count = 0;
        var cursor = index;
        while (cursor < text.Length && text[cursor] == marker)
        {
            cursor++;
            count++;
        }

        return count;
    }

    private static string Slice(string text, int start, int length)
    {
        if (length <= 0 || start < 0 || start + length > text.Length)
            return string.Empty;
        return text.Substring(start, length);
    }

    private static bool SliceEquals(string text, int start, int limit, string token)
    {
        if (start < 0 || start + token.Length > limit || start + token.Length > text.Length)
            return false;
        return text.AsSpan(start, token.Length).SequenceEqual(token);
    }
}
