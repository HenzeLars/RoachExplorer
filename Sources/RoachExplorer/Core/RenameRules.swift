import Foundation

/// One step of a bulk rename, applied in order to the stem of a name.
/// The extension is never touched by any rule.
enum RenameRule: Equatable {
    /// Replace every occurrence of `find` with `with`. An empty `find` does nothing.
    case replace(find: String, with: String)
    /// Search & replace: a regular expression, `$1` and friends in `with`.
    /// An invalid pattern does nothing rather than failing the whole batch.
    case regex(pattern: String, with: String)
    case changeCase(RenameCaseStyle)
    /// Add text in front of, behind, or both sides of the stem.
    case addText(prefix: String, suffix: String)
    /// Number the files: replace the run of digits at the end of the stem
    /// with `start + index`, or append the number when there are no digits.
    /// `padding` zero-fills to that many digits; 0 means no padding.
    case number(start: Int, padding: Int)
}

enum RenameCaseStyle: Equatable {
    case upper, lower, title
}

/// The renaming itself: pure string work, so the rules can be tested
/// without a folder or a window.
enum RenamePlan {
    /// Split a name into stem and extension. A leading dot belongs to the
    /// stem, so ".gitignore" keeps its dot and has no extension.
    static func splitName(_ name: String) -> (stem: String, ext: String) {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else {
            return (name, "")
        }
        let stem = String(name[..<dot])
        return (stem, String(name[name.index(after: dot)...]))
    }

    static func joinName(stem: String, ext: String) -> String {
        ext.isEmpty ? stem : stem + "." + ext
    }

    /// The new name for the item at `index` in the selection.
    static func newName(of name: String, rules: [RenameRule], index: Int) -> String {
        var parts = splitName(name)
        for rule in rules {
            parts.stem = apply(rule, to: parts.stem, index: index)
        }
        return joinName(stem: parts.stem, ext: parts.ext)
    }

    static func newNames(of names: [String], rules: [RenameRule]) -> [String] {
        names.enumerated().map { newName(of: $0.element, rules: rules, index: $0.offset) }
    }

    private static func apply(_ rule: RenameRule, to stem: String, index: Int) -> String {
        switch rule {
        case .replace(let find, let with):
            guard !find.isEmpty else { return stem }
            return stem.replacingOccurrences(of: find, with: with)
        case .regex(let pattern, let with):
            guard let expression = try? NSRegularExpression(pattern: pattern) else {
                return stem
            }
            let range = NSRange(stem.startIndex..., in: stem)
            return expression.stringByReplacingMatches(
                in: stem, range: range, withTemplate: with
            )
        case .changeCase(let style):
            switch style {
            case .upper: return stem.uppercased()
            case .lower: return stem.lowercased()
            case .title: return stem.capitalized
            }
        case .addText(let prefix, let suffix):
            return prefix + stem + suffix
        case .number(let start, let padding):
            let value = String(start + index)
            let digits = padding > 0 && value.count < padding
                ? String(repeating: "0", count: padding - value.count) + value
                : value
            // Replace the trailing run of digits, keep what is in front.
            let runEnd = stem.endIndex
            var runStart = runEnd
            while runStart > stem.startIndex, stem[stem.index(before: runStart)].isNumber {
                runStart = stem.index(before: runStart)
            }
            guard runStart != runEnd else { return stem + digits }
            return String(stem[..<runStart]) + digits
        }
    }

    /// Per item, whether the new name clashes. `folderNames` is every name
    /// in the folder, including the ones being renamed: a name only frees up
    /// when its row actually changes, so an unchanged selection still holds
    /// its name. Compared case-insensitively, because the file systems here
    /// usually are. An unchanged name never clashes, however it is spelled.
    static func conflicts(oldNames: [String], newNames: [String], folderNames: [String]) -> [Bool] {
        guard oldNames.count == newNames.count else {
            return Array(repeating: false, count: newNames.count)
        }
        let changedOlds = Set(
            zip(oldNames, newNames).filter { $0 != $1 }.map { $0.0.lowercased() }
        )
        let occupied = Set(folderNames.map { $0.lowercased() }).subtracting(changedOlds)
        var targets: [String: Int] = [:]
        for (old, new) in zip(oldNames, newNames) where new != old {
            targets[new.lowercased(), default: 0] += 1
        }
        return zip(oldNames, newNames).map { old, new in
            guard new != old else { return false }
            let key = new.lowercased()
            if occupied.contains(key) { return true }
            return (targets[key] ?? 0) > 1
        }
    }
}