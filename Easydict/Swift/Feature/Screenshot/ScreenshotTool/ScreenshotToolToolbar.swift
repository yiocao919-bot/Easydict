//
//  ScreenshotToolToolbar.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import SFSafeSymbols
import SwiftUI

// MARK: - ScreenshotToolToolbar

struct ScreenshotToolToolbar: View {
    // MARK: Internal

    var showsLongCapture = true
    var showsResultActions = true
    let onTranslate: () -> ()
    let onLongCapture: () -> ()
    let onSave: () -> ()
    let onCancel: () -> ()
    let onDone: () -> ()

    var body: some View {
        HStack(spacing: 2) {
            if showsResultActions {
                toolbarButton("screenshot_tool.translate", symbol: .textViewfinder, action: onTranslate)
                if showsLongCapture {
                    toolbarButton("screenshot_tool.long_capture", symbol: .arrowUpAndDown, action: onLongCapture)
                }
                toolbarButton("screenshot_tool.save", symbol: .squareAndArrowDown, action: onSave)
            }
            toolbarButton("screenshot_tool.cancel", symbol: .xmark, action: onCancel)
            toolbarButton("screenshot_tool.done", symbol: .checkmark, action: onDone)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.18), radius: 8, y: 2)
    }

    // MARK: Private

    private func toolbarButton(
        _ titleKey: LocalizedStringKey,
        symbol: SFSymbol,
        action: @escaping () -> ()
    )
        -> some View {
        Button(action: action) {
            Image(systemSymbol: symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Text(titleKey))
        .accessibilityLabel(Text(titleKey))
    }
}

// MARK: - ScreenshotToolToolbarMetrics

enum ScreenshotToolToolbarMetrics {
    static let editingSize = CGSize(width: 162, height: 36)
    static let reviewingSize = CGSize(width: 132, height: 36)
    static let scrollingSize = CGSize(width: 72, height: 36)

    static func size(for phase: ScreenshotToolPhase) -> CGSize {
        switch phase {
        case .editing, .selecting:
            editingSize
        case .reviewing:
            reviewingSize
        case .scrolling:
            scrollingSize
        }
    }
}
