//
//  ScreenshotScrollStitcherTests.swift
//  EasydictTests
//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit
@testable import Easydict
import Testing

// MARK: - ScreenshotScrollStitcherTests

@Suite("Screenshot Scroll Stitcher")
struct ScreenshotScrollStitcherTests {
    @Test("Appends only the newly revealed rows after a downward scroll")
    func appendsDownwardScroll() async throws {
        let page = try makePage(width: 80, height: 240)
        let first = try crop(page, y: 0, height: 80)
        let second = try crop(page, y: 24, height: 80)

        let stitcher = ScreenshotScrollStitcher()
        stitcher.startStitching(with: first)
        stitcher.addImage(second)
        let result = try #require(await stitcher.stopStitching())
        let image = try #require(result.cgImage(forProposedRect: nil, context: nil, hints: nil))

        #expect(image.width == 80)
        #expect(image.height == 104)
    }

    @Test("Keeps the original height when the page does not move")
    func ignoresStationaryFrame() async throws {
        let page = try makePage(width: 80, height: 120)
        let frame = try crop(page, y: 0, height: 80)

        let stitcher = ScreenshotScrollStitcher()
        stitcher.startStitching(with: frame)
        stitcher.addImage(frame)
        let result = try #require(await stitcher.stopStitching())
        let image = try #require(result.cgImage(forProposedRect: nil, context: nil, hints: nil))

        #expect(image.height == 80)
    }

    @Test("Reports skipped content and recovers after scrolling back")
    func reportsSkippedContent() async throws {
        let page = try makePage(width: 80, height: 400)
        let stitcher = ScreenshotScrollStitcher()
        stitcher.startStitching(with: try crop(page, y: 0, height: 80))
        stitcher.addImage(try crop(page, y: 300, height: 80))
        #expect(await stitcher.status() == .lost)

        stitcher.addImage(try crop(page, y: 24, height: 80))
        #expect(await stitcher.status() == .matched)

        stitcher.addImage(try crop(page, y: 300, height: 80))
        _ = await stitcher.stopStitching()
        #expect(stitcher.isIncomplete)
    }
}

private func makePage(width: Int, height: Int) throws -> CGImage {
    let context = try #require(CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))
    for y in 0 ..< height {
        let shade = CGFloat((y * 37) % 200 + 30) / 255
        context.setFillColor(CGColor(red: shade, green: 1 - shade, blue: CGFloat(y % 17) / 17, alpha: 1))
        context.fill(CGRect(x: 0, y: y, width: width, height: 1))
        context.setFillColor(CGColor(gray: CGFloat((y * 13) % 255) / 255, alpha: 1))
        context.fill(CGRect(x: y % width, y: y, width: 6, height: 1))
    }
    return try #require(context.makeImage())
}

private func crop(_ image: CGImage, y: Int, height: Int) throws -> NSImage {
    let cropped = try #require(image.cropping(to: CGRect(x: 0, y: y, width: image.width, height: height)))
    return NSImage(cgImage: cropped, size: NSSize(width: cropped.width, height: cropped.height))
}
