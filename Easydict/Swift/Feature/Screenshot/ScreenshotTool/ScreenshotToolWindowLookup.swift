//
//  ScreenshotToolWindowLookup.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit

enum ScreenshotToolWindowLookup {
    // MARK: Internal

    /// Returns the frontmost on-screen window under the mouse, in the screen's top-left coordinates.
    static func windowRect(at appKitPoint: CGPoint, on screen: NSScreen) -> CGRect? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }

        let currentPID = ProcessInfo.processInfo.processIdentifier
        let primaryHeight = NSScreen.screens.first { $0.frame.origin == .zero }?.frame.height
            ?? NSScreen.main?.frame.height
            ?? screen.frame.height
        let mousePoint = CGPoint(x: appKitPoint.x, y: primaryHeight - appKitPoint.y)
        let screenBounds = CGRect(origin: .zero, size: screen.frame.size)
        let screenTop = primaryHeight - screen.frame.maxY

        for window in windows {
            guard let layer = window[kCGWindowLayer as String] as? Int, layer == 0 else { continue }
            guard let ownerPID = window[kCGWindowOwnerPID as String] as? pid_t, ownerPID != currentPID else { continue }
            let alpha = window[kCGWindowAlpha as String] as? CGFloat ?? 1
            guard alpha > 0.05 else { continue }
            guard let bounds = cgRect(window[kCGWindowBounds as String]) else { continue }
            guard bounds.width >= 40, bounds.height >= 40, bounds.contains(mousePoint) else { continue }

            let local = CGRect(
                x: bounds.minX - screen.frame.minX,
                y: bounds.minY - screenTop,
                width: bounds.width,
                height: bounds.height
            ).intersection(screenBounds)
            guard local.width >= ScreenshotToolGeometry.minimumSide,
                  local.height >= ScreenshotToolGeometry.minimumSide
            else { continue }
            return local.integral
        }
        return nil
    }

    // MARK: Private

    private static func cgRect(_ value: Any?) -> CGRect? {
        guard let dictionary = value as? [String: Any] else { return nil }
        let x = cgFloat(dictionary["X"])
        let y = cgFloat(dictionary["Y"])
        let width = cgFloat(dictionary["Width"])
        let height = cgFloat(dictionary["Height"])
        guard let x, let y, let width, let height else { return nil }
        return CGRect(x: x, y: y, width: width, height: height)
    }

    private static func cgFloat(_ value: Any?) -> CGFloat? {
        if let number = value as? CGFloat { return number }
        if let number = value as? NSNumber { return CGFloat(truncating: number) }
        return nil
    }
}
