//
//  ScreenshotToolGeometry.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import CoreGraphics

// MARK: - ScreenshotToolHandle

enum ScreenshotToolHandle: CaseIterable {
    case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left
}

// MARK: - ScreenshotToolGeometry

enum ScreenshotToolGeometry {
    static let minimumSide: CGFloat = 10
    static let handleSize: CGFloat = 8
    static let toolbarGap: CGFloat = 8

    static func normalized(_ rect: CGRect) -> CGRect {
        CGRect(
            x: min(rect.minX, rect.maxX),
            y: min(rect.minY, rect.maxY),
            width: abs(rect.width),
            height: abs(rect.height)
        )
    }

    static func clamped(_ rect: CGRect, to bounds: CGRect) -> CGRect {
        var result = normalized(rect)
        result.size.width = min(max(result.width, minimumSide), bounds.width)
        result.size.height = min(max(result.height, minimumSide), bounds.height)
        result.origin.x = min(max(result.origin.x, bounds.minX), bounds.maxX - result.width)
        result.origin.y = min(max(result.origin.y, bounds.minY), bounds.maxY - result.height)
        return result.integral
    }

    static func moved(_ rect: CGRect, by delta: CGSize, in bounds: CGRect) -> CGRect {
        clamped(rect.offsetBy(dx: delta.width, dy: delta.height), to: bounds)
    }

    static func resized(_ rect: CGRect, handle: ScreenshotToolHandle, to point: CGPoint, in bounds: CGRect) -> CGRect {
        var minX = rect.minX
        var minY = rect.minY
        var maxX = rect.maxX
        var maxY = rect.maxY

        switch handle {
        case .topLeft:
            minX = point.x
            minY = point.y
        case .top:
            minY = point.y
        case .topRight:
            maxX = point.x
            minY = point.y
        case .right:
            maxX = point.x
        case .bottomRight:
            maxX = point.x
            maxY = point.y
        case .bottom:
            maxY = point.y
        case .bottomLeft:
            minX = point.x
            maxY = point.y
        case .left:
            minX = point.x
        }

        return clamped(CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY), to: bounds)
    }

    static func handlePoint(_ handle: ScreenshotToolHandle, in rect: CGRect) -> CGPoint {
        switch handle {
        case .topLeft: CGPoint(x: rect.minX, y: rect.minY)
        case .top: CGPoint(x: rect.midX, y: rect.minY)
        case .topRight: CGPoint(x: rect.maxX, y: rect.minY)
        case .right: CGPoint(x: rect.maxX, y: rect.midY)
        case .bottomRight: CGPoint(x: rect.maxX, y: rect.maxY)
        case .bottom: CGPoint(x: rect.midX, y: rect.maxY)
        case .bottomLeft: CGPoint(x: rect.minX, y: rect.maxY)
        case .left: CGPoint(x: rect.minX, y: rect.midY)
        }
    }

    static func handle(at point: CGPoint, in rect: CGRect) -> ScreenshotToolHandle? {
        let radius = handleSize
        return ScreenshotToolHandle.allCases.first { handle in
            let handlePoint = handlePoint(handle, in: rect)
            return hypot(point.x - handlePoint.x, point.y - handlePoint.y) <= radius
        }
    }

    /// Places the toolbar under the selection, then above it, then inside it.
    static func toolbarFrame(selection: CGRect, toolbarSize: CGSize, screenSize: CGSize) -> CGRect {
        let maxX = max(0, screenSize.width - toolbarSize.width)
        let x = min(max(selection.midX - toolbarSize.width / 2, 0), maxX)

        let belowY = selection.maxY + toolbarGap
        if belowY + toolbarSize.height <= screenSize.height {
            return CGRect(x: x, y: belowY, width: toolbarSize.width, height: toolbarSize.height)
        }

        let aboveY = selection.minY - toolbarGap - toolbarSize.height
        if aboveY >= 0 {
            return CGRect(x: x, y: aboveY, width: toolbarSize.width, height: toolbarSize.height)
        }

        let insideY = min(
            max(selection.maxY - toolbarGap - toolbarSize.height, selection.minY + toolbarGap),
            max(0, screenSize.height - toolbarSize.height)
        )
        return CGRect(x: x, y: insideY, width: toolbarSize.width, height: toolbarSize.height)
    }
}
