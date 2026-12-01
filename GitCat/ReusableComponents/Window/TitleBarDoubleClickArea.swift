//
//  TitleBarDoubleClickArea.swift
//  GitCat
//
//  Created by Filip Čulig on 30.11.2026..
//

import SwiftUI

// MARK: - TitleBarDoubleClickArea -

struct TitleBarDoubleClickArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { DoubleClickView() }

    func updateNSView(_ view: NSView, context: Context) { }
}

// MARK: - DoubleClickView -

private final class DoubleClickView: NSView {
    override func mouseDown(with event: NSEvent) {
        guard event.clickCount == 2, let window else {
            super.mouseDown(with: event)
            return
        }

        // The action chosen in System Settings › Desktop & Dock. AppKit has no API for it, and the key is missing until
        // the user changes the setting.
        switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
        case "Minimize": window.performMiniaturize(nil)
        case "None": break
        default: window.performZoom(nil)
        }
    }
}
