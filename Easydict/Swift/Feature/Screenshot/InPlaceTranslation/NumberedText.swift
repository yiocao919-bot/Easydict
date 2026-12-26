//
//  NumberedText.swift
//  Easydict
//

import Foundation

/// Joins texts as `[1] …` lines, so one request can translate many blocks and keep their order.
enum NumberedText {
    // MARK: Internal

    static func batches(of indices: [Int], texts: [String], limit: Int) -> [[Int]] {
        var batches: [[Int]] = []
        var length = 0
        for index in indices {
            if batches.isEmpty || length + texts[index].count > limit {
                batches.append([])
                length = 0
            }
            batches[batches.count - 1].append(index)
            length += texts[index].count
        }
        return batches
    }

    static func join(_ texts: [String]) -> String {
        texts.enumerated().map { "[\($0.offset + 1)] \($0.element)" }.joined(separator: "\n")
    }

    /// Returns nil for each number that is missing from the output.
    static func split(_ output: String, count: Int) -> [String?] {
        var results = [String?](repeating: nil, count: count)
        let lines = output.replacingOccurrences(of: "\"\"\"", with: "")
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        var current: Int?
        for line in lines {
            if let (number, text) = parse(line), (1 ... count).contains(number) {
                current = number - 1
                results[number - 1] = text.isEmpty ? nil : text
            } else if let current {
                results[current] = [results[current], line].compactMap { $0 }.joined(separator: " ")
            }
        }
        // Some services drop the numbers but keep the lines.
        if current == nil, lines.count == count { return lines }
        return results
    }

    // MARK: Private

    private static func parse(_ line: String) -> (Int, String)? {
        let pattern = #"^[\[［【]\s*(\d+)\s*[\]］】]\s*(.*)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let numberRange = Range(match.range(at: 1), in: line), let number = Int(line[numberRange]),
              let textRange = Range(match.range(at: 2), in: line)
        else { return nil }
        return (number, String(line[textRange]))
    }
}
