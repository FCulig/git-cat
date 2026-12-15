//
//  GitCatApp.swift
//  GitCat
//
//  Created by Filip Čulig on 27.09.2023..
//

import SwiftUI

@main
struct GitCatApp: App {
    @StateObject private var rootViewModel = RootViewModel()
    
    var body: some Scene {
        WindowGroup {
            RootView(viewModel: rootViewModel)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    rootViewModel.refreshAfterActivation()
                }
        }
        // Welcome screen draws under the title bar. Window size and title bar are adjusted per screen by
        // `WindowConfigurator`.
        .windowStyle(.hiddenTitleBar)
    }
}
