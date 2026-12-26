//
//  InPlaceTranslation.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit

/// Captures an area and shows it with the translation drawn over the original text.
@MainActor
enum InPlaceTranslation {
    static func begin() {
        Screenshot.shared.startCapture { image, screen, _ in
            guard let image = image?.toCGImage(), let screen else { return }
            let area = Screenshot.shared.lastScreenshotRect
            let origin = CGPoint(x: screen.frame.minX + area.minX, y: screen.frame.maxY - area.minY)
            CaptureResultWindow.show(
                image, scale: screen.backingScaleFactor, on: screen, origin: origin, translate: true
            )
        }
    }
}
