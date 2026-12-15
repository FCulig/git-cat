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
    static func present(completion: @escaping (URL) -> Void) {
        let openPanel = NSOpenPanel()
        openPanel.message = "Choose a folder that contains a Git repository."
        openPanel.prompt = "Open"
        openPanel.allowsMultipleSelection = false
        openPanel.canChooseDirectories = true
        openPanel.canChooseFiles = false

        let handleResult = { [openPanel] (response: NSApplication.ModalResponse) in
            guard response == .OK, let url = openPanel.url else { return }
            completion(url)
        }

        // The key window can be a popover that is closing, so the sheet goes on the main window.
        if let window = NSApp.mainWindow ?? NSApp.keyWindow {
            openPanel.beginSheetModal(for: window, completionHandler: handleResult)
        } else {
            handleResult(openPanel.runModal())
        }
    }
}
