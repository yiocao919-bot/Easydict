//
//  ScreenshotScrollCapture.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit

// MARK: - ScreenshotScrollCapture

enum ScreenshotScrollCapture {
    /// Captures the live selection under the overlay so the frozen screenshot and toolbar stay out of the frame.
    static func image(below window: NSWindow, screen: NSScreen, rect: CGRect) -> CGImage? {
        guard rect.width >= 1, rect.height >= 1 else { return nil }
        let primaryHeight = NSScreen.screens.first { $0.frame.origin == .zero }?.frame.height
            ?? NSScreen.main?.frame.height
            ?? screen.frame.height
        let screenTop = primaryHeight - screen.frame.maxY
        let captureRect = CGRect(
            x: screen.frame.minX + rect.minX,
            y: screenTop + rect.minY,
            width: rect.width,
            height: rect.height
        )
        return CGWindowListCreateImage(
            captureRect,
            .optionOnScreenBelowWindow,
            CGWindowID(window.windowNumber),
            [.boundsIgnoreFraming, .bestResolution]
        )
    }
}
