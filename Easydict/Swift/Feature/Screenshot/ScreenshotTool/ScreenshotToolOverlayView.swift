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
    let onLongCapture: () -> ()
    let onSave: () -> ()
    let onCancel: () -> ()
    let onDone: () -> ()

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                backgroundImage
                dimLayer
                highlightLayer
                resultLayer
                selectionChrome
                interactionLayer
                if state.phase == .editing || state.phase == .reviewing {
                    toolbar(in: geometry.size)
                }
                if state.phase == .scrolling, let preview = state.previewImage {
                    previewPanel(preview, in: geometry.size)
                }
                if let noticeKey = state.noticeKey {
                    notice(noticeKey)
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
                    guard state.canSelect() else { return }
                    if state.dragStart == nil {
                        state.beginDrag(at: value.startLocation)
                    }
                    state.updateDrag(to: value.location)
                } else if state.phase == .editing {
                    if state.dragStart == nil {
                        state.beginEditDrag(at: value.startLocation)
                    }
                    state.updateDrag(to: value.location)
                }
            }
            .onEnded { value in
                if state.phase == .selecting {
                    guard state.canSelect() else { return }
                    state.endDrag(at: value.location)
                } else if state.phase == .editing, state.dragStart != nil {
                    state.endDrag(at: value.location)
                }
            }
    }

    private var backgroundImage: some View {
        Image(decorative: state.image, scale: state.scale)
            .resizable()
            .interpolation(.none)
            .mask {
                if state.showsLiveSelection, !state.selectedRect.isEmpty {
                    Rectangle()
                        .overlay {
                            Rectangle()
                                .frame(width: state.selectedRect.width, height: state.selectedRect.height)
                                .position(x: state.selectedRect.midX, y: state.selectedRect.midY)
                                .blendMode(.destinationOut)
                        }
                        .compositingGroup()
                } else {
                    Rectangle()
                }
            }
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

    private var resultLayer: some View {
        Group {
            if state.phase == .reviewing, let preview = state.previewImage, !state.selectedRect.isEmpty {
                Image(decorative: preview, scale: state.scale)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: state.selectedRect.width, height: state.selectedRect.height)
                    .background(Color.black.opacity(0.72))
                    .clipped()
                    .position(x: state.selectedRect.midX, y: state.selectedRect.midY)
            }
        }
    }

    private var selectionChrome: some View {
        Group {
            if state.phase != .selecting, !state.selectedRect.isEmpty {
                Rectangle()
                    .stroke(Color.white, lineWidth: 1)
                    .frame(width: state.selectedRect.width, height: state.selectedRect.height)
                    .position(x: state.selectedRect.midX, y: state.selectedRect.midY)

                if state.phase == .editing {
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
                if state.phase == .editing || state.phase == .reviewing {
                    onDone()
                }
            }
            .allowsHitTesting(state.phase != .scrolling)
    }

    private func toolbar(in screenSize: CGSize) -> some View {
        let frame = ScreenshotToolGeometry.toolbarFrame(
            selection: state.selectedRect,
            toolbarSize: ScreenshotToolToolbarMetrics.size(for: state.phase),
            screenSize: screenSize
        )
        return ScreenshotToolToolbar(
            showsLongCapture: state.phase == .editing,
            showsResultActions: true,
            onTranslate: onTranslate,
            onLongCapture: onLongCapture,
            onSave: onSave,
            onCancel: onCancel,
            onDone: onDone
        )
        .position(x: frame.midX, y: frame.midY)
    }

    /// Drawn in the overlay, which live frames exclude, so it never ends up in the long screenshot.
    private func notice(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.red.opacity(0.88), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .frame(width: max(state.selectedRect.width - 16, 200))
            .position(x: state.selectedRect.midX, y: state.selectedRect.minY + 28)
            .allowsHitTesting(false)
    }

    private func previewPanel(_ image: CGImage, in screenSize: CGSize) -> some View {
        let width: CGFloat = 120
        let height = min(220, width * CGFloat(image.height) / CGFloat(max(image.width, 1)))
        let x = min(state.selectedRect.maxX + 12 + width / 2, screenSize.width - width / 2 - 8)
        let y = min(max(state.selectedRect.minY + height / 2, height / 2 + 8), screenSize.height - height / 2 - 8)
        return Image(decorative: image, scale: state.scale)
            .resizable()
            .interpolation(.none)
            .scaledToFit()
            .frame(width: width, height: height)
            .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.35), lineWidth: 1)
            }
            .position(x: max(x, width / 2 + 8), y: y)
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
