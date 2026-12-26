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
    private var activeScreen: NSScreen?

    private func showOverlays() {
        hideOverlays()
        for screen in NSScreen.screens {
            guard let image = screen.captureDisplayImage() else { continue }
            let state = ScreenshotToolState(screen: screen, image: image)
            let view = ScreenshotToolOverlayView(
                state: state,
                onTranslate: { [weak self] in self?.translateSelection() },
                onSave: { [weak self] in self?.saveSelection() },
                onCancel: { [weak self] in self?.cancel() },
                onDone: { [weak self] in self?.finish(copyImage: true) }
            )
            let hostingView = ScreenshotToolHostingView(rootView: view)
            hostingView.onMouseMoved = { [weak self, weak state] in
                guard let self, let state else { return }
                activeScreen = screen
                state.updateHover(at: NSEvent.mouseLocation)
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
                    self?.finish(copyImage: true)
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
        let screen = activeScreen ?? NSScreen.currentMouseScreen() ?? NSScreen.main
        guard let screen, let state = states[screen], state.phase == .editing else { return nil }
        guard let image = crop(state) else { return nil }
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
        let selection = currentSelection()
        tearDown()
        guard copyImage, let selection else { return }
        let image = NSImage(
            cgImage: selection.1,
            size: CGSize(
                width: CGFloat(selection.1.width) / selection.0.scale,
                height: CGFloat(selection.1.height) / selection.0.scale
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
        let scale = state.scale
        tearDown()
        MainActor.assumeIsolated {
            CaptureResultWindow.show(image, scale: scale, on: screen, origin: origin, translate: true)
        }
    }

    private func saveSelection() {
        guard let selection = currentSelection() else { return }
        let image = NSImage(
            cgImage: selection.1,
            size: CGSize(
                width: CGFloat(selection.1.width) / selection.0.scale,
                height: CGFloat(selection.1.height) / selection.0.scale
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

    private func tearDown() {
        keyboardEventTap.finish()
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
            self.eventMonitor = nil
        }
        hideOverlays()
        NSCursor.pop()
        isActive = false
        sessionID = nil
        activeScreen = nil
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
