//
//  CaptureResultWindow.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - CaptureResultWindow

/// Shows a captured image with in-place translation, copy and save actions.
@MainActor
final class CaptureResultWindow: NSObject, NSWindowDelegate {
    // MARK: Internal

    /// - Parameters:
    ///   - scale: Pixels per point of the source screen.
    ///   - origin: Top-left corner of the captured area in AppKit coordinates.
    static func show(
        _ image: CGImage, scale: CGFloat, on screen: NSScreen, origin: CGPoint? = nil, translate: Bool
    ) {
        let controller = CaptureResultWindow(image, scale: scale, on: screen, origin: origin)
        windows.insert(controller)
        NSApplication.shared.activateApp()
        controller.window.makeKeyAndOrderFront(nil)
        if translate { controller.model.toggleTranslation() }
    }

    func windowWillClose(_ notification: Notification) {
        model.cancel()
        Self.windows.remove(self)
    }

    // MARK: Private

    /// Keeps open windows alive.
    private static var windows: Set<CaptureResultWindow> = []

    private let model: CaptureResultModel
    private let window: NSWindow

    private init(_ image: CGImage, scale: CGFloat, on screen: NSScreen, origin: CGPoint?) {
        self.model = CaptureResultModel(image: image, scale: scale)
        let visible = screen.visibleFrame.insetBy(dx: 20, dy: 20)
        let barHeight: CGFloat = 44
        let size = CGSize(
            width: min(max(model.pointSize.width, 380), visible.width),
            height: min(model.pointSize.height + barHeight, visible.height - 30)
        )
        self.window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false
        )
        super.init()
        window.title = String(localized: "capture_result.title")
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: CaptureResultView(model: model))
        window.setContentSize(size)
        window.contentMinSize = CGSize(width: 380, height: 140)
        window.delegate = self

        let frame = window.frame
        guard let origin else {
            window.setFrameOrigin(CGPoint(x: visible.midX - frame.width / 2, y: visible.midY - frame.height / 2))
            return
        }
        // Put the image over the captured area where the screen has room.
        let titleHeight = frame.height - size.height
        window.setFrameOrigin(CGPoint(
            x: min(max(origin.x, visible.minX), visible.maxX - frame.width),
            y: min(max(origin.y + titleHeight - frame.height, visible.minY), visible.maxY - frame.height)
        ))
    }
}

// MARK: - CaptureResultModel

@MainActor
final class CaptureResultModel: ObservableObject {
    // MARK: Lifecycle

    init(image: CGImage, scale: CGFloat) {
        self.original = image
        self.scale = scale
    }

    // MARK: Internal

    @Published private(set) var isTranslating = false
    @Published private(set) var showsTranslation = false
    @Published private(set) var errorMessage: String?

    var image: CGImage { showsTranslation ? translated ?? original : original }

    var pointSize: CGSize {
        CGSize(width: CGFloat(original.width) / scale, height: CGFloat(original.height) / scale)
    }

    /// Switches between the original and the translation, translating on first use.
    func toggleTranslation() {
        guard !isTranslating else { return }
        guard translated == nil else {
            showsTranslation.toggle()
            return
        }
        isTranslating = true
        errorMessage = nil
        let original = original
        task = Task { [weak self] in
            let result: Result<CGImage, Error>
            do {
                result = try await .success(ImageTranslator().translate(original))
            } catch {
                result = .failure(error)
            }
            guard let self, !Task.isCancelled else { return }
            isTranslating = false
            switch result {
            case let .success(image):
                translated = image
                showsTranslation = true
            case let .failure(error):
                logError("Failed to translate image: \(error)")
                errorMessage = error.localizedDescription
            }
        }
    }

    func cancel() { task?.cancel() }

    func copy() {
        NSImage(cgImage: image, size: pointSize).writeToPasteboard()
        AppToast.showCopied()
    }

    func save() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "Easydict \(String.fileTimestampFormatter().string(from: .now)).png"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if !NSImage(cgImage: image, size: pointSize).write(to: url, using: .png) {
            errorMessage = String(localized: "capture_result.save_failed")
        }
    }

    // MARK: Private

    private let original: CGImage
    private let scale: CGFloat
    private var translated: CGImage?
    private var task: Task<(), Never>?
}

// MARK: - CaptureResultView

private struct CaptureResultView: View {
    @ObservedObject var model: CaptureResultModel

    var body: some View {
        VStack(spacing: 0) {
            ScrollingImage(image: model.image, size: model.pointSize)
            Divider()
            HStack(spacing: 8) {
                if model.isTranslating {
                    ProgressView().controlSize(.small)
                    Text("capture_result.translating").foregroundStyle(.secondary)
                } else if let message = model.errorMessage {
                    Text(message).foregroundStyle(.red).lineLimit(1).help(message)
                }
                Spacer()
                Button(model.showsTranslation ? "capture_result.show_original" : "capture_result.translate") {
                    model.toggleTranslation()
                }
                .disabled(model.isTranslating)
                Button("capture_result.copy") { model.copy() }.keyboardShortcut("c")
                Button("capture_result.save") { model.save() }.keyboardShortcut("s")
            }
            .padding(.horizontal, 12)
            .frame(height: 43)
        }
    }
}

// MARK: - ScrollingImage

/// Draws only the visible part, because long images exceed the size of a single layer.
private struct ScrollingImage: NSViewRepresentable {
    final class Canvas: NSView {
        var image: CGImage? { didSet { if image !== oldValue { needsDisplay = true } } }

        override var isFlipped: Bool { true }

        override func draw(_ dirtyRect: NSRect) {
            guard let image, let context = NSGraphicsContext.current?.cgContext else { return }
            let scale = CGFloat(image.width) / bounds.width
            let source = CGRect(
                x: dirtyRect.minX * scale, y: dirtyRect.minY * scale,
                width: dirtyRect.width * scale, height: dirtyRect.height * scale
            ).integral.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
            guard !source.isEmpty, let part = image.cropping(to: source) else { return }
            context.translateBy(x: source.minX / scale, y: source.maxY / scale)
            context.scaleBy(x: 1, y: -1)
            context.draw(part, in: CGRect(x: 0, y: 0, width: source.width / scale, height: source.height / scale))
        }
    }

    let image: CGImage
    let size: CGSize

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.allowsMagnification = true
        scrollView.documentView = Canvas(frame: CGRect(origin: .zero, size: size))
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        (scrollView.documentView as? Canvas)?.image = image
    }
}
