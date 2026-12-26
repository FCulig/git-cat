//
//  RepositoryOpenPanel.swift
//  GitCat
//
//  Created by Filip Čulig on 10.12.2026..
//

import AppKit

// MARK: - RepositoryOpenPanel -
enum RepositoryOpenPanel {
    /// Calls `completion` with the chosen folder, which isn't checked to be a git repository.
    static func present(message: String = "Choose a folder that contains a Git repository.",
                        prompt: String = "Open",
                        startingAt directory: URL? = nil,
                        completion: @escaping (URL) -> Void) {
        let openPanel = NSOpenPanel()
        openPanel.message = message
        openPanel.prompt = prompt
        if let directory { openPanel.directoryURL = directory }
        openPanel.allowsMultipleSelection = false
        openPanel.canChooseDirectories = true
        openPanel.canChooseFiles = false
        openPanel.canCreateDirectories = true

        let handleResult = { [openPanel] (response: NSApplication.ModalResponse) in
            guard response == .OK, let url = openPanel.url else { return }
            completion(url)
        }

        // The key window can be a popover that is closing, so the sheet goes on the main window.
        if let window = NSApp.mainWindow ?? NSApp.keyWindow {
            // A window shows one sheet at a time, so a second one goes on top of the first.
            openPanel.beginSheetModal(for: window.attachedSheet ?? window, completionHandler: handleResult)
        } else {
            handleResult(openPanel.runModal())
        }
    }
}
