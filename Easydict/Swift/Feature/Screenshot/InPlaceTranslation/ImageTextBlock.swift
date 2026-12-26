//
//  ImageTextBlock.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import CoreGraphics
import Foundation

// MARK: - ImageTextLine

/// A recognized line in image pixels, with a `top-left` origin.
struct ImageTextLine: Equatable {
    var text: String
    var rect: CGRect
}

// MARK: - ImageTextBlock

/// Lines that form one paragraph and should be translated together.
struct ImageTextBlock: Equatable {
    // MARK: Internal

    private(set) var lines: [ImageTextLine]

    var rect: CGRect { lines.dropFirst().reduce(lines[0].rect) { $0.union($1.rect) } }

    var lineHeight: CGFloat { lines.map(\.rect.height).reduce(0, +) / CGFloat(lines.count) }

    var text: String {
        lines.dropFirst().reduce(lines[0].text) { joined, line in
            guard let last = joined.unicodeScalars.last, let first = line.text.unicodeScalars.first else {
                return joined + line.text
            }
            let needsSpace = !Self.isUnspaced(last) && !Self.isUnspaced(first)
            return joined + (needsSpace ? " " : "") + line.text
        }
    }

    /// Groups lines into paragraphs by size, spacing and alignment.
    static func group(_ lines: [ImageTextLine]) -> [ImageTextBlock] {
        var blocks: [ImageTextBlock] = []
        let usable = lines.filter { !$0.text.isEmpty && $0.rect.width > 0 && $0.rect.height > 0 }
        for line in usable.sorted(by: { ($0.rect.minY, $0.rect.minX) < ($1.rect.minY, $1.rect.minX) }) {
            let index = blocks.indices.filter { blocks[$0].accepts(line) }.min {
                abs(blocks[$0].lines[0].rect.minX - line.rect.minX)
                    < abs(blocks[$1].lines[0].rect.minX - line.rect.minX)
            }
            if let index {
                blocks[index].lines.append(line)
            } else {
                blocks.append(ImageTextBlock(lines: [line]))
            }
        }
        return blocks
    }

    // MARK: Private

    /// Chinese and Japanese lines join without a space.
    private static func isUnspaced(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x3000 ... 0x30FF, 0x3400 ... 0x9FFF, 0xF900 ... 0xFAFF, 0xFF00 ... 0xFFEF: true
        default: false
        }
    }

    private func accepts(_ line: ImageTextLine) -> Bool {
        let last = lines[lines.count - 1].rect
        let size = min(last.height, line.rect.height)
        let gap = line.rect.minY - last.maxY
        guard max(last.height, line.rect.height) < size * 1.35,
              gap > -size * 0.5, gap < size * 0.9,
              abs(last.minX - line.rect.minX) < size * 1.2
        else { return false }
        // A line that stops well short of the paragraph width ends it, as in menus and lists.
        let width = max(rect.width, line.rect.width)
        return last.width > width * 0.7
    }
}
