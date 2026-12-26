//
//  ScreenshotTool.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit
import Carbon
import SwiftUI
import UniformTypeIdentifiers

// MARK: - ScreenshotTool

@objc
final class ScreenshotTool: NSObject {
    // MARK: Internal

    @objc static let shared = ScreenshotTool()

    @objc private(set) var isActive = false

    @objc
    func begin() {
        if isActive || Screenshot.shared.isTakingScreenshot {
            return
        }
        guard CGPreflightScreenCaptureAccess() else {
            if !hasRequestedPermission {
                hasRequestedPermission = true
                CGRequestScreenCaptureAccess()
            } else {
                Screenshot.shared.showScreenCapturePermissionAlert()
            }
            return
        }

        isActive = true
        sessionID = UUID()
        NSCursor.crosshair.push()
        cursorPushed = true
        setupKeyboard()
        showOverlays()
        if overlayWindows.isEmpty {
            cancel()
        }
    }

    @objc
    func cancel() {
        finish(copyImage: false)
    }

    // MARK: Private

    private var hasRequestedPermission = false
    private var sessionID: UUID?
    private var overlayWindows: [NSScreen: NSWindow] = [:]
    private var states: [NSScreen: ScreenshotToolState] = [:]
    private let keyboardEventTap = ScreenshotKeyboardEventTap()
    private var eventMonitor: Any?
    private var lostFrameCount = 0
    private var cursorPushed = false
    private var scrollMonitor: Any?
    private var scrollTimer: Timer?
    private var scrollToolbarWindow: NSWindow?
    private var stitcher: ScreenshotScrollStitcher?
    private var isCapturingScrollFrame = false
    private var isFinishingLongCapture = false
    private var resultImage: CGImage?
    private var resultScale: CGFloat = 1

    /// The screen that holds the selection, wherever the mouse is now.
    private var activeScreen: NSScreen? {
        states.values.first { $0.phase != .selecting }?.screen
    }

    private var isScrolling: Bool {
        states.values.contains { $0.phase == .scrolling }
    }

    private func showOverlays() {
        hideOverlays()
        for screen in NSScreen.screens {
            guard let image = screen.captureDisplayImage() else { continue }
            let state = ScreenshotToolState(screen: screen, image: image)
            state.canSelect = { [weak self, weak state] in
                guard let self, let activeScreen else { return true }
                return activeScreen == state?.screen
            }
            let view = ScreenshotToolOverlayView(
                state: state,
                onTranslate: { [weak self] in self?.translateSelection() },
                onLongCapture: { [weak self] in self?.startLongCapture() },
                onSave: { [weak self] in self?.saveSelection() },
                onCancel: { [weak self] in self?.cancel() },
                onDone: { [weak self] in self?.finish(copyImage: true) }
            )
            let hostingView = ScreenshotToolHostingView(rootView: view)
            hostingView.onMouseMoved = { [weak state] in
                state?.updateHover(at: NSEvent.mouseLocation)
            }

            let window = ScreenshotOverlayWindow(
                contentRect: screen.frame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            window.level = .screenSaver
            window.acceptsMouseMovedEvents = true
            window.backgroundColor = .clear
            window.isOpaque = false
            window.animationBehavior = .none
            window.hidesOnDeactivate = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.contentView = hostingView
            overlayWindows[screen] = window
            states[screen] = state
            window.orderFrontRegardless()
        }
    }

    private func setupKeyboard() {
        _ = keyboardEventTap.start(onFailure: {}) { [weak self] event in
            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let key = Int(event.keyCode)
            let switchesApplication = modifiers.contains(.command)
                && [kVK_Tab, kVK_Space, kVK_ANSI_Grave].contains(key)
            let switchesSpace = modifiers.contains(.control)
                && [kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow, kVK_Space].contains(key)
            let opensForceQuit = modifiers.contains([.command, .option]) && key == kVK_Escape
            if switchesApplication || switchesSpace || opensForceQuit {
                return .init(consumesEvent: false) { self?.cancel() }
            }
            return .init {
                if key == kVK_Escape {
                    self?.cancel()
                } else if key == kVK_Return || key == kVK_ANSI_KeypadEnter {
                    if self?.isScrolling == true {
                        self?.finishLongCapture()
                    } else {
                        self?.finish(copyImage: true)
                    }
                }
            }
        }
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown) { [weak self] event in
            guard let self, isActive else { return event }
            cancel()
            return nil
        }
    }

    private func currentSelection() -> (ScreenshotToolState, CGImage)? {
        guard let activeScreen, let state = states[activeScreen] else { return nil }
        if state.phase == .reviewing, let resultImage {
            return (state, resultImage)
        }
        guard state.phase == .editing, let image = crop(state) else { return nil }
        return (state, image)
    }

    private func crop(_ state: ScreenshotToolState) -> CGImage? {
        let rect = state.selectedRect
        let scaled = CGRect(
            x: rect.origin.x * state.scale,
            y: rect.origin.y * state.scale,
            width: rect.width * state.scale,
            height: rect.height * state.scale
        ).integral
        return state.image.cropping(to: scaled)
    }

    private func finish(copyImage: Bool) {
        guard isActive else { return }
        if isScrolling {
            if copyImage {
                finishLongCapture(copyAfter: true)
            } else {
                tearDown()
            }
            return
        }
        let selection = currentSelection()
        tearDown()
        guard copyImage, let selection else { return }
        let scale = selection.0.phase == .reviewing ? resultScale : selection.0.scale
        let image = NSImage(
            cgImage: selection.1,
            size: CGSize(
                width: CGFloat(selection.1.width) / scale,
                height: CGFloat(selection.1.height) / scale
            )
        )
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image])
    }

    private func translateSelection() {
        guard let selection = currentSelection() else { return }
        let state = selection.0
        let rect = state.selectedRect
        let origin = CGPoint(
            x: state.screen.frame.minX + rect.minX,
            y: state.screen.frame.maxY - rect.minY
        )
        let image = selection.1
        let screen = state.screen
        let scale = state.phase == .reviewing ? resultScale : state.scale
        tearDown()
        MainActor.assumeIsolated {
            CaptureResultWindow.show(image, scale: scale, on: screen, origin: origin, translate: true)
        }
    }

    private func saveSelection() {
        guard let selection = currentSelection() else { return }
        let scale = selection.0.phase == .reviewing ? resultScale : selection.0.scale
        let image = NSImage(
            cgImage: selection.1,
            size: CGSize(
                width: CGFloat(selection.1.width) / scale,
                height: CGFloat(selection.1.height) / scale
            )
        )
        tearDown()
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "Screenshot.png"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        _ = image.write(to: url, using: .png)
    }

    private func startLongCapture() {
        guard isActive, let screen = activeScreen,
              let state = states[screen], state.phase == .editing,
              let window = overlayWindows[screen]
        else { return }

        resultImage = nil
        lostFrameCount = 0
        state.noticeKey = nil
        resultScale = state.scale
        state.phase = .scrolling
        state.previewImage = nil
        state.resultPixelHeight = 0
        for overlay in overlayWindows.values {
            overlay.ignoresMouseEvents = true
        }
        if cursorPushed {
            NSCursor.pop()
            cursorPushed = false
        }
        showScrollToolbar(for: state)

        let stitcher = ScreenshotScrollStitcher()
        self.stitcher = stitcher
        guard let first = liveFrame(for: state, window: window) else {
            self.stitcher = nil
            state.phase = .editing
            restoreOverlayInput()
            return
        }
        stitcher.startStitching(with: nsImage(first, scale: state.scale))
        state.resultPixelHeight = first.height
        startScrollMonitoring()
    }

    private func finishLongCapture(copyAfter: Bool = false) {
        guard isScrolling, let stitcher, !isFinishingLongCapture else { return }
        isFinishingLongCapture = true
        stopScrollMonitoring()
        let session = sessionID
        let screen = activeScreen
        let state = screen.flatMap { states[$0] }
        Task { @MainActor in
            await stitcher.waitForPendingImages()
            guard self.isActive, self.sessionID == session else { return }
            if let state, let window = screen.flatMap({ self.overlayWindows[$0] }),
               let frame = self.liveFrame(for: state, window: window) {
                stitcher.addImage(self.nsImage(frame, scale: state.scale))
            }
            let status = await stitcher.status()
            let image = await stitcher.stopStitching()
            guard self.isActive, self.sessionID == session else { return }
            self.stitcher = nil
            self.isFinishingLongCapture = false
            guard let state, let image,
                  let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
            else {
                state?.phase = .editing
                state?.noticeKey = nil
                self.restoreOverlayInput()
                return
            }
            self.resultImage = cgImage
            self.resultScale = state.scale
            state.previewImage = cgImage
            state.resultPixelHeight = cgImage.height
            state.phase = .reviewing
            let isIncomplete = stitcher.isIncomplete
            state.noticeKey = switch status {
            case .tooLong: "screenshot_tool.notice_too_long"
            case .lost: "screenshot_tool.notice_incomplete"
            case .matched: isIncomplete ? "screenshot_tool.notice_incomplete" : nil
            }
            self.restoreOverlayInput()
            if copyAfter, !isIncomplete {
                self.finish(copyImage: true)
            }
        }
    }

    private func startScrollMonitoring() {
        stopScrollMonitoring()
        scrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] _ in
            DispatchQueue.main.async { self?.captureScrollFrame() }
        }
        scrollTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
            self?.captureScrollFrame()
        }
    }

    private func stopScrollMonitoring() {
        if let scrollMonitor {
            NSEvent.removeMonitor(scrollMonitor)
            self.scrollMonitor = nil
        }
        scrollTimer?.invalidate()
        scrollTimer = nil
    }

    private func captureScrollFrame() {
        guard isScrolling, !isCapturingScrollFrame,
              let screen = activeScreen, let state = states[screen],
              let window = overlayWindows[screen], let stitcher,
              let frame = liveFrame(for: state, window: window)
        else { return }
        isCapturingScrollFrame = true
        let session = sessionID
        stitcher.addImage(nsImage(frame, scale: state.scale))
        Task { @MainActor in
            await stitcher.waitForPendingImages()
            guard self.isActive, self.sessionID == session, self.isScrolling else {
                self.isCapturingScrollFrame = false
                return
            }
            let status = await stitcher.status()
            guard self.isActive, self.sessionID == session, self.isScrolling else {
                self.isCapturingScrollFrame = false
                return
            }
            self.updateNotice(for: status, state: state)
            if let preview = await stitcher.previewImage(),
               let cgImage = preview.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                state.previewImage = cgImage
                state.resultPixelHeight = cgImage.height
            }
            self.isCapturingScrollFrame = false
        }
    }

    /// Waits for a few unmatched frames, so a single frame caught mid-scroll does not flash a warning.
    private func updateNotice(for status: ScreenshotScrollStatus, state: ScreenshotToolState) {
        lostFrameCount = status == .lost ? lostFrameCount + 1 : 0
        switch status {
        case .matched: state.noticeKey = nil
        case .lost: if lostFrameCount >= 3 { state.noticeKey = "screenshot_tool.notice_lost" }
        case .tooLong: state.noticeKey = "screenshot_tool.notice_too_long"
        }
    }

    private func liveFrame(for state: ScreenshotToolState, window: NSWindow) -> CGImage? {
        ScreenshotScrollCapture.image(below: window, screen: state.screen, rect: state.selectedRect)
    }

    private func nsImage(_ image: CGImage, scale: CGFloat) -> NSImage {
        NSImage(
            cgImage: image,
            size: CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        )
    }

    private func showScrollToolbar(for state: ScreenshotToolState) {
        scrollToolbarWindow?.orderOut(nil)
        let size = ScreenshotToolToolbarMetrics.scrollingSize
        let local = ScreenshotToolGeometry.toolbarFrame(
            selection: state.selectedRect,
            toolbarSize: size,
            screenSize: state.screen.frame.size
        )
        let frame = CGRect(
            x: state.screen.frame.minX + local.minX,
            y: state.screen.frame.maxY - local.maxY,
            width: size.width,
            height: size.height
        )
        let toolbar = ScreenshotToolToolbar(
            showsLongCapture: false,
            showsResultActions: false,
            onTranslate: {},
            onLongCapture: {},
            onSave: {},
            onCancel: { [weak self] in self?.cancel() },
            onDone: { [weak self] in self?.finishLongCapture() }
        )
        let window = ScreenshotOverlayWindow(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        window.level = .screenSaver
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.contentView = ScreenshotToolHostingView(rootView: toolbar)
        window.orderFrontRegardless()
        scrollToolbarWindow = window
    }

    private func restoreOverlayInput() {
        for overlay in overlayWindows.values {
            overlay.ignoresMouseEvents = false
        }
        scrollToolbarWindow?.orderOut(nil)
        scrollToolbarWindow = nil
        if isActive, !cursorPushed {
            NSCursor.crosshair.push()
            cursorPushed = true
        }
    }

    private func tearDown() {
        stopScrollMonitoring()
        stitcher = nil
        resultImage = nil
        isCapturingScrollFrame = false
        isFinishingLongCapture = false
        scrollToolbarWindow?.orderOut(nil)
        scrollToolbarWindow = nil
        keyboardEventTap.finish()
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
            self.eventMonitor = nil
        }
        hideOverlays()
        if cursorPushed {
            NSCursor.pop()
            cursorPushed = false
        }
        isActive = false
        sessionID = nil
    }

    private func hideOverlays() {
        for window in overlayWindows.values {
            window.orderOut(nil)
        }
        overlayWindows.removeAll()
        states.removeAll()
    }
}

extension NSScreen {
    fileprivate func captureDisplayImage() -> CGImage? {
        let screenNumber = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        guard let displayID = screenNumber?.uint32Value else { return nil }
        return CGDisplayCreateImage(displayID)
    }
}
