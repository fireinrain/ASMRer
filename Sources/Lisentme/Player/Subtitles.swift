import Foundation
import CoreFoundation

/// Decodes subtitle / text resources, mirroring the original's charset
/// auto-detection (UTF-8/16, Shift_JIS, EUC-JP, ISO-2022-JP, EUC-KR, GB18030,
/// Big5, Windows-125x…).
enum TextEncoding {
    static func decode(_ data: Data) -> String {
        if data.isEmpty { return "" }
        // BOM first.
        if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            return String(data: data.dropFirst(3), encoding: .utf8) ?? ""
        }
        if data.starts(with: [0xFF, 0xFE]) {
            return String(data: data, encoding: .utf16LittleEndian) ?? ""
        }
        if data.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16BigEndian) ?? ""
        }
        if let text = String(data: data, encoding: .utf8) { return text }

        let candidates: [String.Encoding] = [
            .shiftJIS, .japaneseEUC, .iso2022JP,
            cf(.GB_18030_2000), cf(.big5_HKSCS_1999), cf(.big5), cf(.EUC_KR),
            .windowsCP1251, .windowsCP1252,
        ]
        for encoding in candidates {
            if let text = String(data: data, encoding: encoding), !text.isEmpty {
                return text
            }
        }
        return String(decoding: data, as: UTF8.self)
    }

    private static func cf(_ encoding: CFStringEncodings) -> String.Encoding {
        String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(encoding.rawValue)))
    }
}

struct SubtitleCue: Identifiable, Hashable, Sendable {
    var id: Int
    var start: Double
    var end: Double
    var text: String
}

/// Parses VTT / SRT / LRC / ASS / SSA / MicroDVD subtitles.
enum SubtitleParser {
    static func parse(_ text: String, format: String) -> [SubtitleCue] {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let cues: [SubtitleCue]
        switch format.lowercased() {
        case "srt": cues = parseSRT(normalized)
        case "lrc": cues = parseLRC(normalized)
        case "ass", "ssa": cues = parseASS(normalized)
        case "sub": cues = parseMicroDVD(normalized)
        default: cues = parseVTT(normalized)
        }
        if cues.isEmpty { return parsePlain(normalized) }
        return cues.enumerated().map { index, cue in
            var copy = cue
            copy.id = index
            return copy
        }
    }

    private static func timestamp(_ value: String) -> Double? {
        let text = value.trimmingCharacters(in: .whitespaces)
        let pattern = #"(?:(\d+):)?(\d+):(\d+)(?:[.,](\d+))?"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
        else { return nil }
        func group(_ index: Int) -> String? {
            guard let range = Range(match.range(at: index), in: text) else { return nil }
            return String(text[range])
        }
        let hours = Double(group(1) ?? "0") ?? 0
        let minutes = Double(group(2) ?? "0") ?? 0
        let seconds = Double(group(3) ?? "0") ?? 0
        let fraction = Double("0." + (group(4) ?? "0")) ?? 0
        return hours * 3600 + minutes * 60 + seconds + fraction
    }

    private static func clean(_ text: String) -> String {
        var value = text
        value = value.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        value = value.replacingOccurrences(of: #"\{\\[^}]+\}"#, with: "", options: .regularExpression)
        value = value.replacingOccurrences(of: #"\{[^}]*\}"#, with: "", options: .regularExpression)
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func parseVTT(_ text: String) -> [SubtitleCue] {
        var cues: [SubtitleCue] = []
        let blocks = text.components(separatedBy: "\n\n")
        for block in blocks {
            let lines = block.split(separator: "\n", omittingEmptySubsequences: false)
            guard let timingIndex = lines.firstIndex(where: { $0.contains("-->") }) else { continue }
            let timing = lines[timingIndex].components(separatedBy: "-->")
            guard timing.count == 2,
                  let start = timestamp(timing[0]),
                  let end = timestamp(
                      timing[1].trimmingCharacters(in: .whitespaces)
                          .components(separatedBy: " ").first ?? timing[1]
                  )
            else { continue }
            let content = lines.dropFirst(timingIndex + 1).joined(separator: "\n")
            let cleaned = clean(content)
            if !cleaned.isEmpty {
                cues.append(SubtitleCue(id: cues.count, start: start, end: end, text: cleaned))
            }
        }
        return cues
    }

    private static func parseSRT(_ text: String) -> [SubtitleCue] {
        var cues: [SubtitleCue] = []
        let blocks = text.components(separatedBy: "\n\n")
        for block in blocks {
            let lines = block.split(separator: "\n", omittingEmptySubsequences: false)
            guard let timingIndex = lines.firstIndex(where: { $0.contains("-->") }) else { continue }
            let timing = lines[timingIndex].components(separatedBy: "-->")
            guard timing.count == 2,
                  let start = timestamp(timing[0]),
                  let end = timestamp(timing[1])
            else { continue }
            let content = lines.dropFirst(timingIndex + 1).joined(separator: "\n")
            let cleaned = clean(content)
            if !cleaned.isEmpty {
                cues.append(SubtitleCue(id: cues.count, start: start, end: end, text: cleaned))
            }
        }
        return cues
    }

    private static func parseLRC(_ text: String) -> [SubtitleCue] {
        var timed: [(Double, String)] = []
        for line in text.split(separator: "\n") {
            let lineText = String(line)
            let pattern = #"\[(\d+):(\d+(?:[.:]\d+)?)\](.*)"#
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: lineText, range: NSRange(lineText.startIndex..., in: lineText))
            else { continue }
            func group(_ index: Int) -> String {
                guard let range = Range(match.range(at: index), in: lineText) else { return "" }
                return String(lineText[range])
            }
            let minutes = Double(group(1)) ?? 0
            let seconds = Double(group(2).replacingOccurrences(of: ":", with: ".")) ?? 0
            let content = clean(group(3))
            guard !content.isEmpty else { continue }
            timed.append((minutes * 60 + seconds, content))
        }
        timed.sort { $0.0 < $1.0 }
        return timed.enumerated().map { index, entry in
            let end = index + 1 < timed.count ? timed[index + 1].0 : entry.0 + 4
            return SubtitleCue(id: index, start: entry.0, end: end, text: entry.1)
        }
    }

    private static func assTime(_ value: String) -> Double? {
        let parts = value.trimmingCharacters(in: .whitespaces).split(separator: ":")
        guard parts.count >= 3,
              let hours = Double(parts[0]), let minutes = Double(parts[1]),
              let seconds = Double(parts[2].replacingOccurrences(of: ",", with: "."))
        else { return nil }
        return hours * 3600 + minutes * 60 + seconds
    }

    private static func parseASS(_ text: String) -> [SubtitleCue] {
        var cues: [SubtitleCue] = []
        var fields: [String] = []
        var inEvents = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.lowercased().hasPrefix("[events]") { inEvents = true; continue }
            if trimmed.hasPrefix("[") && !trimmed.lowercased().hasPrefix("[events]") { inEvents = false; continue }
            guard inEvents else { continue }
            if trimmed.lowercased().hasPrefix("format:") {
                fields = trimmed.dropFirst("format:".count)
                    .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
                continue
            }
            guard trimmed.lowercased().hasPrefix("dialogue:") else { continue }
            let payload = trimmed.dropFirst("dialogue:".count)
            let parts = payload.split(separator: ",", maxSplits: max(0, fields.count - 1), omittingEmptySubsequences: false)
            var start = "", end = "", content = ""
            if fields.isEmpty {
                // Default SSA/ASS layout.
                if parts.count >= 10 {
                    start = String(parts[1]); end = String(parts[2])
                    content = parts[9...].joined(separator: ",")
                }
            } else {
                for (index, field) in fields.enumerated() where index < parts.count {
                    switch field {
                    case "start": start = String(parts[index])
                    case "end": end = String(parts[index])
                    case "text": content = parts[index...].joined(separator: ",")
                    default: break
                    }
                }
            }
            guard let startTime = assTime(start), let endTime = assTime(end) else { continue }
            let cleaned = clean(content.replacingOccurrences(of: "\\N", with: "\n"))
            if !cleaned.isEmpty {
                cues.append(SubtitleCue(id: cues.count, start: startTime, end: endTime, text: cleaned))
            }
        }
        return cues
    }

    private static func parseMicroDVD(_ text: String) -> [SubtitleCue] {
        var fps = 25.0
        var cues: [SubtitleCue] = []
        for line in text.split(separator: "\n") {
            let lineText = String(line)
            let pattern = #"^\{(\d+)\}\{(\d+)\}(.*)$"#
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: lineText, range: NSRange(lineText.startIndex..., in: lineText)),
                  let s = Range(match.range(at: 1), in: lineText),
                  let e = Range(match.range(at: 2), in: lineText),
                  let c = Range(match.range(at: 3), in: lineText),
                  let start = Double(lineText[s]), let end = Double(lineText[e])
            else { continue }
            let content = String(lineText[c]).replacingOccurrences(of: "|", with: "\n")
            let cleaned = clean(content)
            if cleaned.hasPrefix("25.") || cleaned.hasPrefix("23.") {
                if let value = Double(cleaned) { fps = value }
                continue
            }
            guard !cleaned.isEmpty else { continue }
            cues.append(SubtitleCue(id: cues.count, start: start / fps, end: end / fps, text: cleaned))
        }
        return cues
    }

    private static func parsePlain(_ text: String) -> [SubtitleCue] {
        text.split(separator: "\n").enumerated().compactMap { index, line in
            let cleaned = clean(String(line))
            guard !cleaned.isEmpty else { return nil }
            let start = Double(index) * 3
            return SubtitleCue(id: index, start: start, end: start + 3, text: cleaned)
        }
    }

    /// Index of the cue active at `time`, using a binary search.
    static func index(at time: Double, in cues: [SubtitleCue]) -> Int? {
        guard !cues.isEmpty else { return nil }
        var low = 0
        var high = cues.count - 1
        var found: Int?
        while low <= high {
            let mid = (low + high) / 2
            if cues[mid].start <= time {
                found = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        guard let index = found else { return nil }
        return time <= cues[index].end + 0.15 ? index : nil
    }

    /// The next cue while waiting between two lines.
    static func waiting(at time: Double, in cues: [SubtitleCue]) -> Int? {
        guard index(at: time, in: cues) == nil else { return nil }
        return cues.firstIndex { $0.start > time }
    }
}
