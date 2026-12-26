//
//  ScreenshotToolState.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit
import SwiftUI

// MARK: - ScreenshotToolPhase

enum ScreenshotToolPhase {
    case selecting
    case editing
    case scrolling
    case reviewing
}

// MARK: - ScreenshotToolState

final class ScreenshotToolState: ObservableObject {
    // MARK: Lifecycle

    init(screen: NSScreen, image: CGImage) {
        self.screen = screen
        self.image = image
        self.scale = screen.backingScaleFactor
    }

    // MARK: Internal

    let screen: NSScreen
    let image: CGImage
    let scale: CGFloat

    @Published var phase: ScreenshotToolPhase = .selecting
    @Published var hoverRect: CGRect = .zero
    @Published var selectedRect: CGRect = .zero
    @Published var dragStart: CGPoint?
    @Published var previewImage: CGImage?
    @Published var resultPixelHeight = 0
    /// Tells the user when the long screenshot is missing content.
    @Published var noticeKey: LocalizedStringKey?

    /// Only one screen can hold a selection at a time.
    var canSelect: () -> Bool = { true }

    var screenBounds: CGRect {
        CGRect(origin: .zero, size: screen.frame.size)
    }

    var activeRect: CGRect {
        if phase != .selecting || !selectedRect.isEmpty {
            return selectedRect
        }
        return hoverRect
    }

    var showsLiveSelection: Bool {
        phase == .scrolling
    }

    var pixelSizeText: String {
        let rect = selectedRect.isEmpty ? hoverRect : selectedRect
        guard !rect.isEmpty else { return "" }
        let width = Int((rect.width * scale).rounded())
        let height = resultPixelHeight > 0 ? resultPixelHeight : Int((rect.height * scale).rounded())
        return "\(width) × \(height)"
    }

    func updateHover(at appKitPoint: CGPoint) {
        guard phase == .selecting else { return }
        guard canSelect() else {
            hoverRect = .zero
            return
        }
        hoverRect = ScreenshotToolWindowLookup.windowRect(at: appKitPoint, on: screen) ?? .zero
    }

    func beginDrag(at point: CGPoint) {
        dragStart = point
        if phase == .selecting {
            selectedRect = .zero
        }
    }

    func updateDrag(to point: CGPoint) {
        guard let dragStart else { return }
        if phase != .selecting, phase != .editing {
            return
        }
        if phase == .selecting {
            selectedRect = ScreenshotToolGeometry.normalized(CGRect(
                x: dragStart.x,
                y: dragStart.y,
                width: point.x - dragStart.x,
                height: point.y - dragStart.y
            )).intersection(screenBounds)
            hoverRect = .zero
            return
        }

        if let handle = activeHandle {
            selectedRect = ScreenshotToolGeometry.resized(resizeStartRect, handle: handle, to: point, in: screenBounds)
        } else if isMoving {
            let delta = CGSize(width: point.x - dragStart.x, height: point.y - dragStart.y)
            selectedRect = ScreenshotToolGeometry.moved(moveStartRect, by: delta, in: screenBounds)
        }
    }

    func endDrag(at point: CGPoint) {
        defer {
            dragStart = nil
            activeHandle = nil
            isMoving = false
        }

        if phase == .editing {
            updateDrag(to: point)
            return
        }

        if phase != .selecting {
            return
        }

        let distance = dragStart.map { hypot(point.x - $0.x, point.y - $0.y) } ?? 0
        if distance < 4, let windowRect = ScreenshotToolWindowLookup.windowRect(
            at: NSEvent.mouseLocation,
            on: screen
        ) {
            selectedRect = windowRect
        }

        guard selectedRect.width >= ScreenshotToolGeometry.minimumSide,
              selectedRect.height >= ScreenshotToolGeometry.minimumSide
        else {
            selectedRect = .zero
            return
        }
        selectedRect = ScreenshotToolGeometry.clamped(selectedRect, to: screenBounds)
        phase = .editing
        hoverRect = .zero
    }

    func beginEditDrag(at point: CGPoint) {
        guard phase == .editing else { return }
        dragStart = point
        moveStartRect = selectedRect
        resizeStartRect = selectedRect
        activeHandle = ScreenshotToolGeometry.handle(at: point, in: selectedRect)
        isMoving = activeHandle == nil && selectedRect.contains(point)
    }

    // MARK: Private

    private var activeHandle: ScreenshotToolHandle?
    private var isMoving = false
    private var moveStartRect: CGRect = .zero
    private var resizeStartRect: CGRect = .zero
}
