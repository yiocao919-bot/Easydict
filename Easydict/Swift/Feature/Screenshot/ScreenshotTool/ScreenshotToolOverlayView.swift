//
//  ScreenshotToolOverlayView.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import SwiftUI

// MARK: - ScreenshotToolOverlayView

struct ScreenshotToolOverlayView: View {
    // MARK: Internal

    @ObservedObject var state: ScreenshotToolState

    let onTranslate: () -> ()
    let onSave: () -> ()
    let onCancel: () -> ()
    let onDone: () -> ()

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                backgroundImage
                dimLayer
                highlightLayer
                selectionChrome
                interactionLayer
                if state.phase == .editing {
                    toolbar(in: geometry.size)
                }
            }
        }
        .ignoresSafeArea()
    }

    // MARK: Private

    private var sizeLabelPosition: CGPoint {
        let rect = state.selectedRect
        let x = min(max(rect.minX + 36, 40), state.screen.frame.width - 40)
        let y = max(rect.minY - 14, 12)
        return CGPoint(x: x, y: y)
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                if state.phase == .selecting {
                    if state.dragStart == nil {
                        state.beginDrag(at: value.startLocation)
                    }
                    state.updateDrag(to: value.location)
                } else {
                    if state.dragStart == nil {
                        state.beginEditDrag(at: value.startLocation)
                    }
                    state.updateDrag(to: value.location)
                }
            }
            .onEnded { value in
                if state.phase == .selecting {
                    state.endDrag(at: value.location)
                } else if state.dragStart != nil {
                    state.endDrag(at: value.location)
                }
            }
    }

    private var backgroundImage: some View {
        Image(decorative: state.image, scale: state.scale)
            .resizable()
            .interpolation(.none)
    }

    private var dimLayer: some View {
        Rectangle()
            .fill(Color.black.opacity(0.38))
            .mask {
                Rectangle()
                    .overlay {
                        if !state.activeRect.isEmpty {
                            Rectangle()
                                .frame(width: state.activeRect.width, height: state.activeRect.height)
                                .position(x: state.activeRect.midX, y: state.activeRect.midY)
                                .blendMode(.destinationOut)
                        }
                    }
                    .compositingGroup()
            }
    }

    private var highlightLayer: some View {
        Group {
            if state.phase == .selecting, !state.hoverRect.isEmpty {
                Rectangle()
                    .stroke(Color.accentColor, lineWidth: 2)
                    .frame(width: state.hoverRect.width, height: state.hoverRect.height)
                    .position(x: state.hoverRect.midX, y: state.hoverRect.midY)
            }
        }
    }

    private var selectionChrome: some View {
        Group {
            if state.phase == .editing, !state.selectedRect.isEmpty {
                Rectangle()
                    .stroke(Color.white, lineWidth: 1)
                    .frame(width: state.selectedRect.width, height: state.selectedRect.height)
                    .position(x: state.selectedRect.midX, y: state.selectedRect.midY)

                ForEach(Array(ScreenshotToolHandle.allCases.enumerated()), id: \.offset) { _, handle in
                    let point = ScreenshotToolGeometry.handlePoint(handle, in: state.selectedRect)
                    Circle()
                        .fill(Color.white)
                        .overlay { Circle().stroke(Color.accentColor, lineWidth: 1) }
                        .frame(
                            width: ScreenshotToolGeometry.handleSize,
                            height: ScreenshotToolGeometry.handleSize
                        )
                        .position(point)
                }

                Text(state.pixelSizeText)
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .position(sizeLabelPosition)
            } else if state.phase == .selecting, !state.selectedRect.isEmpty {
                Rectangle()
                    .stroke(Color.white, lineWidth: 1)
                    .frame(width: state.selectedRect.width, height: state.selectedRect.height)
                    .position(x: state.selectedRect.midX, y: state.selectedRect.midY)

                Text(state.pixelSizeText)
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .position(sizeLabelPosition)
            }
        }
    }

    private var interactionLayer: some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(dragGesture)
            .onTapGesture(count: 2) {
                if state.phase == .editing {
                    onDone()
                }
            }
    }

    private func toolbar(in screenSize: CGSize) -> some View {
        let frame = ScreenshotToolGeometry.toolbarFrame(
            selection: state.selectedRect,
            toolbarSize: ScreenshotToolToolbarMetrics.size,
            screenSize: screenSize
        )
        return ScreenshotToolToolbar(
            onTranslate: onTranslate,
            onSave: onSave,
            onCancel: onCancel,
            onDone: onDone
        )
        .position(x: frame.midX, y: frame.midY)
    }
}

// MARK: - ScreenshotToolHostingView

final class ScreenshotToolHostingView<Content: View>: NSHostingView<Content> {
    var onMouseMoved: (() -> ())?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        super.updateTrackingAreas()
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.activeAlways, .mouseMoved, .inVisibleRect, .enabledDuringMouseDrag],
            owner: self,
            userInfo: nil
        ))
    }

    override func mouseMoved(with event: NSEvent) {
        onMouseMoved?()
        super.mouseMoved(with: event)
    }

    override func resetCursorRects() {
        discardCursorRects()
        addCursorRect(bounds, cursor: .crosshair)
    }
}
