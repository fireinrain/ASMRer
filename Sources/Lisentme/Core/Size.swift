import Foundation

/// Parses sizes such as "10GB" / "512 MB" (binary units), like `src/size.ts`.
enum Size {
    static func parse(_ input: String?) -> Int64? {
        guard var text = input?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return nil
        }
        text = text.uppercased()
        let pattern = #"^(\d+(?:\.\d+)?)\s*(B|KB|MB|GB|TB)?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let numberRange = Range(match.range(at: 1), in: text),
              let number = Double(text[numberRange]), number >= 0
        else { return nil }
        var unit = "B"
        if let unitRange = Range(match.range(at: 2), in: text) { unit = String(text[unitRange]) }
        let factor: Double
        switch unit {
        case "TB": factor = 1024 * 1024 * 1024 * 1024
        case "GB": factor = 1024 * 1024 * 1024
        case "MB": factor = 1024 * 1024
        case "KB": factor = 1024
        default: factor = 1
        }
        return Int64((number * factor).rounded())
    }

    static func format(_ bytes: Int64, digits: Int = 1) -> String {
        guard bytes > 0 else { return "0 B" }
        let units = ["B", "KB", "MB", "GB", "TB"]
        var value = Double(bytes)
        var unit = 0
        while value >= 1024, unit < units.count - 1 {
            value /= 1024
            unit += 1
        }
        if unit == 0 { return String(format: "%.0f B", value) }
        return String(format: "%.\(digits)f %@", value, units[unit])
    }

    /// Free space of the volume containing `path`, in bytes.
    static func freeSpace(at path: String) -> Int64? {
        guard !path.isEmpty else { return nil }
        let url = URL(fileURLWithPath: path)
        guard let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey]),
              let capacity = values.volumeAvailableCapacity
        else { return nil }
        return Int64(capacity)
    }
}
