//
//  TranslatedImageRenderer.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit

// MARK: - TranslatedImageRenderer

/// Draws translations over the original text, matching its background, color and size.
struct TranslatedImageRenderer {
    // MARK: Internal

    /// - Parameter translations: Text for each block; nil keeps the original pixels.
    static func render(
        _ image: CGImage,
        blocks: [ImageTextBlock],
        translations: [String?]
    )
        -> CGImage? {
        let width = image.width, height = image.height
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ),
              let data = context.data
        else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        context.draw(image, in: bounds)

        // Sample every block before any of them is painted over.
        let bitmap = Bitmap(
            bytes: data.assumingMemoryBound(to: UInt8.self), width: width, height: height
        )
        let items = zip(blocks, translations).compactMap { block, text -> Item? in
            guard let text, !text.isEmpty else { return nil }
            let fills = block.lines.map { line in
                let padding = line.rect.height * 0.15
                let area = line.rect.insetBy(dx: -padding, dy: -padding).integral.intersection(bounds)
                return (area, bitmap.borderColor(of: area))
            }
            let background = fills[0].1
            let foreground = bitmap.textColor(in: block.lines[0].rect.integral.intersection(bounds), on: background)
            // Paragraphs wrap within their own width; a single line may grow into blank space.
            let growth = block.lines.count > 1 ? 0 : bitmap.blankWidth(rightOf: fills[0].0, matching: background)
            return Item(block: block, text: text, fills: fills, foreground: foreground, growth: growth)
        }

        // Use the image coordinates of the blocks: `top-left` origin.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        for item in items {
            for (area, color) in item.fills {
                context.setFillColor(color.cgColor)
                context.fill(area)
            }
        }

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        for item in items { draw(item, in: bounds, obstacles: blocks) }
        return context.makeImage()
    }

    // MARK: Private

    private struct Item {
        let block: ImageTextBlock
        let text: String
        let fills: [(CGRect, NSColor)]
        let foreground: NSColor
        /// Blank pixels to the right of the block.
        let growth: CGFloat
    }

    private static func draw(_ item: Item, in bounds: CGRect, obstacles: [ImageTextBlock]) {
        let area = availableArea(for: item.block, growth: item.growth, in: bounds, obstacles: obstacles)
        let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        let preferred = item.block.lineHeight * 0.82
        var size = preferred
        var text = attributed(item.text, size: size, color: item.foreground)
        var needed = text.boundingRect(with: CGSize(width: area.width, height: .infinity), options: options)
        while needed.height > area.height, size > max(8, preferred * 0.5) {
            size *= 0.94
            text = attributed(item.text, size: size, color: item.foreground)
            needed = text.boundingRect(with: CGSize(width: area.width, height: .infinity), options: options)
        }
        // Center within the original lines when the translation needs less room.
        let original = item.block.rect
        let top = max(area.minY, original.minY + max(0, (original.height - needed.height) / 2))
        text.draw(
            with: CGRect(x: area.minX, y: top, width: area.width, height: max(needed.height, area.maxY - top)),
            options: options
        )
    }

    /// Lets a translation use empty space to the right without reaching other text.
    private static func availableArea(
        for block: ImageTextBlock, growth: CGFloat, in bounds: CGRect, obstacles: [ImageTextBlock]
    )
        -> CGRect {
        let slack = block.lineHeight * 0.25
        var area = block.rect.insetBy(dx: 0, dy: -slack)
        let row = CGRect(x: area.minX, y: area.minY, width: bounds.maxX - area.minX, height: area.height)
        let nextText = obstacles
            .filter { $0 != block && $0.rect.intersects(row) && $0.rect.minX >= block.rect.maxX }
            .map(\.rect.minX).min() ?? bounds.maxX
        let room = nextText - block.lineHeight * 0.5 - area.minX
        area.size.width = max(area.width, min(room, area.width * 1.6, area.width + growth))
        return area.intersection(bounds)
    }

    private static func attributed(_ text: String, size: CGFloat, color: NSColor) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byWordWrapping
        return NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: size), .foregroundColor: color, .paragraphStyle: style,
        ])
    }
}

// MARK: - Bitmap

/// Reads RGBA pixels with a `top-left` origin.
private struct Bitmap {
    // MARK: Internal

    let bytes: UnsafeMutablePointer<UInt8>
    let width: Int
    let height: Int

    /// The most common color along the edge of an area, which is normally free of text.
    func borderColor(of rect: CGRect) -> NSColor {
        let (left, top, right, bottom) = edges(rect)
        guard right > left, bottom > top else { return .white }
        var counts: [Int: (count: Int, sum: SIMD3<Int>)] = [:]
        func add(_ x: Int, _ y: Int) {
            let pixel = self[x, y]
            let key = (pixel.x >> 3) << 10 | (pixel.y >> 3) << 5 | pixel.z >> 3
            let entry = counts[key] ?? (0, .zero)
            counts[key] = (entry.count + 1, entry.sum &+ pixel)
        }
        for x in left ..< right { add(x, top); add(x, bottom - 1) }
        for y in top ..< bottom { add(left, y); add(right - 1, y) }
        guard let best = counts.values.max(by: { $0.count < $1.count }) else { return .white }
        return color(best.sum / best.count)
    }

    /// How far the background continues to the right of an area.
    func blankWidth(rightOf rect: CGRect, matching background: NSColor) -> CGFloat {
        let (_, top, right, bottom) = edges(rect)
        guard bottom > top else { return 0 }
        let base = SIMD3(
            Int(background.redComponent * 255), Int(background.greenComponent * 255),
            Int(background.blueComponent * 255)
        )
        var x = right
        while x < width {
            for y in stride(from: top, to: bottom, by: 2) {
                let delta = self[x, y] &- base
                if abs(delta.x) + abs(delta.y) + abs(delta.z) > 36 { return CGFloat(x - right) }
            }
            x += 1
        }
        return CGFloat(x - right)
    }

    /// The average of the pixels that stand out most from the background.
    func textColor(in rect: CGRect, on background: NSColor) -> NSColor {
        let (left, top, right, bottom) = edges(rect)
        let base = SIMD3(
            Int(background.redComponent * 255), Int(background.greenComponent * 255),
            Int(background.blueComponent * 255)
        )
        var pixels: [(distance: Int, pixel: SIMD3<Int>)] = []
        for y in stride(from: top, to: bottom, by: 1) {
            for x in stride(from: left, to: right, by: 2) {
                let delta = self[x, y] &- base
                pixels.append((abs(delta.x) + abs(delta.y) + abs(delta.z), self[x, y]))
            }
        }
        guard let strongest = pixels.map(\.distance).max(), strongest > 60 else {
            return base.x + base.y + base.z > 384 ? .black : .white
        }
        let text = pixels.filter { $0.distance * 5 >= strongest * 4 }
        return color(text.reduce(SIMD3<Int>.zero) { $0 &+ $1.pixel } / text.count)
    }

    // MARK: Private

    private subscript(x: Int, y: Int) -> SIMD3<Int> {
        let offset = (y * width + x) * 4
        return SIMD3(Int(bytes[offset]), Int(bytes[offset + 1]), Int(bytes[offset + 2]))
    }

    private func edges(_ rect: CGRect) -> (Int, Int, Int, Int) {
        guard !rect.isNull else { return (0, 0, 0, 0) }
        return (
            max(0, Int(rect.minX)), max(0, Int(rect.minY)),
            min(width, Int(rect.maxX)), min(height, Int(rect.maxY))
        )
    }

    private func color(_ value: SIMD3<Int>) -> NSColor {
        NSColor(
            srgbRed: CGFloat(value.x) / 255, green: CGFloat(value.y) / 255, blue: CGFloat(value.z) / 255, alpha: 1
        )
    }
}
