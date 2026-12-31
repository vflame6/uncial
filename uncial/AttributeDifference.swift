import AppKit

/// Where a text's attributes differ from the ones it should have, so that a styling pass can change
/// those stretches and leave the rest alone. A layout manager lays out again whatever its text storage
/// reports as edited: a pass that rewrote every attribute had the whole document laid out again, from
/// estimates, for one changed line.
enum AttributeDifference {
    /// The lines of `current` whose attributes are not `target`'s, in order, neighbors joined. The two
    /// hold the same text, whose line breaks `lines` knows.
    ///
    /// The two are read side by side, run by run, through Core Foundation: it hands out each run's
    /// own dictionary, and an attributed string keeps one dictionary for all its runs of the same
    /// attributes, shared with every other string's, so two runs that are alike are nearly always the
    /// very same object. (Halving the text and comparing `attributedSubstring(from:)` copies, as this
    /// did before, made every copy look its runs' dictionaries up again by their hash: 83 ms of a
    /// keystroke's 230 in a text of 185,000 characters.)
    static func lines(of current: NSAttributedString, differingFrom target: NSAttributedString, lines: LineIndex) -> [NSRange] {
        let length = min(current.length, target.length)
        guard length > 0 else { return [] }
        let left = current as CFAttributedString
        let right = target as CFAttributedString
        var ranges: [NSRange] = []
        var index = 0
        var leftRun = CFRange()
        var rightRun = CFRange()
        while index < length {
            let has = CFAttributedStringGetAttributes(left, index, &leftRun)
            let wants = CFAttributedStringGetAttributes(right, index, &rightRun)
            let end = max(index + 1, min(leftRun.location + leftRun.length, rightRun.location + rightRun.length, length))
            if has === wants || CFEqual(has, wants) {
                index = end
                continue
            }
            // Every line the stretch has a character of, whole.
            let start = lines.start(ofLine: lines.line(at: index))
            let stop = min(lines.start(ofLine: lines.line(at: end - 1) + 1), length)
            let range = NSRange(location: start, length: stop - start)
            if let last = ranges.last, NSMaxRange(last) >= range.location {
                ranges[ranges.count - 1] = NSUnionRange(last, range)
            } else {
                ranges.append(range)
            }
            index = max(end, stop)
        }
        return ranges
    }
}
