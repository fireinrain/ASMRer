import Foundation

/// Port of the original `shared/i18n.ts` lookup: Simplified Chinese is the
/// source language (the key itself), other languages are dictionaries with
/// `{name}` placeholders and numeric placeholder fallback.
final class I18n {
    static let shared = I18n()

    private var dictionaries: [Language: [String: String]] = [:]
    private var matcherCache: [Language: [PlaceholderMatcher]] = [:]

    private struct PlaceholderMatcher {
        let regex: NSRegularExpression
        let names: [String]
        let template: String
    }

    private init() {
        load(.en, resource: "en")
        load(.ja, resource: "ja")
        load(.zhTW, resource: "zh-tw")
    }

    private func load(_ language: Language, resource: String) {
        guard
            let url = Bundle.module.url(forResource: resource, withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let dictionary = try? JSONDecoder().decode([String: String].self, from: data)
        else { return }
        dictionaries[language] = dictionary
    }

    func translate(_ text: String, language: Language) -> String {
        guard !text.isEmpty, language != .zhCN else { return text }
        guard let dictionary = dictionaries[language] else { return text }
        if let direct = dictionary[text] { return direct }

        // Numeric placeholders: "已选 3 个标签" shares one "已选 {n} 个标签" entry.
        let numberPattern = try? NSRegularExpression(pattern: "\\d+")
        let template = numberPattern?.stringByReplacingMatches(
            in: text,
            range: NSRange(text.startIndex..., in: text),
            withTemplate: "{n}"
        ) ?? text
        if let translated = dictionary[template] {
            let numbers = matches(pattern: "\\d+", in: text)
            var index = 0
            var result = translated
            while let range = result.range(of: "{n}") {
                let replacement = index < numbers.count ? numbers[index] : "{n}"
                result.replaceSubrange(range, with: replacement)
                index += 1
            }
            return result
        }

        for matcher in matchers(for: language) {
            let full = NSRange(text.startIndex..., in: text)
            guard let match = matcher.regex.firstMatch(in: text, range: full) else { continue }
            var values: [String: String] = [:]
            for (index, name) in matcher.names.enumerated() {
                let group = index + 1
                if group < match.numberOfRanges,
                   let range = Range(match.range(at: group), in: text) {
                    values[name] = String(text[range])
                }
            }
            var result = matcher.template
            for (name, value) in values {
                result = result.replacingOccurrences(of: "{\(name)}", with: value)
            }
            return result
        }
        return text
    }

    private func matches(pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range, in: text).map { String(text[$0]) }
        }
    }

    private func matchers(for language: Language) -> [PlaceholderMatcher] {
        if let cached = matcherCache[language] { return cached }
        var matchers: [PlaceholderMatcher] = []
        for (key, template) in dictionaries[language] ?? [:] {
            guard key.contains("{"), key.contains("}") else { continue }
            var names: [String] = []
            var source = ""
            // Split on {placeholder} segments, escaping literal parts.
            let parts = key.split(separator: "{", omittingEmptySubsequences: false)
            for (index, part) in parts.enumerated() {
                if index == 0 {
                    source += NSRegularExpression.escapedPattern(for: String(part))
                    continue
                }
                guard let closing = part.firstIndex(of: "}") else {
                    source += NSRegularExpression.escapedPattern(for: "{" + part)
                    continue
                }
                let name = String(part[part.startIndex..<closing])
                let rest = String(part[part.index(after: closing)...])
                names.append(name)
                source += "(.+?)" + NSRegularExpression.escapedPattern(for: rest)
            }
            guard let regex = try? NSRegularExpression(pattern: "^\(source)$") else { continue }
            matchers.append(PlaceholderMatcher(regex: regex, names: names, template: template))
        }
        matcherCache[language] = matchers
        return matchers
    }
}
