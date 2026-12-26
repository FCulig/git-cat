//
//  AddRemoteViewModel.swift
//  GitCat
//
//  Created by Filip Čulig on 26.12.2026..
//

import Foundation

// MARK: - AddRemoteViewModel -
@MainActor
final class AddRemoteViewModel: ObservableObject, Identifiable {
    // MARK: - Private properties -

    private let gitService: GitService

    // MARK: - Public properties -

    @Published var name = "origin"
    @Published var url = ""
    @Published private(set) var isWorking = false
    @Published private(set) var errorMessage: String?

    var onClose: (() -> Void)?

    var canSubmit: Bool {
        !isWorking && !trimmedName.isEmpty && !trimmedURL.isEmpty
    }

    // MARK: - Initializer -

    init(gitService: GitService) {
        self.gitService = gitService
    }
}

// MARK: - Public methods -

extension AddRemoteViewModel {
    func submit() async {
        guard canSubmit else { return }
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }

        do {
            try await gitService.addRemote(name: trimmedName, url: trimmedURL)
            onClose?()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func cancel() {
        onClose?()
    }
}

// MARK: - Private methods -

private extension AddRemoteViewModel {
    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var trimmedURL: String { url.trimmingCharacters(in: .whitespacesAndNewlines) }
}
