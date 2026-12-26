//
//  RepositorySetupViewModel.swift
//  GitCat
//
//  Created by Filip Čulig on 26.12.2026..
//

import Foundation

// MARK: - RepositorySetupMode -
enum RepositorySetupMode {
    case create
    case clone
}

// MARK: - RepositorySetupViewModel -
@MainActor
final class RepositorySetupViewModel: ObservableObject, Identifiable {
    // MARK: - Private properties -

    private let service: RepositorySetupService
    private var setupTask: Task<Void, Never>?
    private var hasEditedName = false

    // MARK: - Public properties -

    let mode: RepositorySetupMode

    @Published var remote = "" {
        didSet {
            if !hasEditedName { name = RepositorySetupService.repositoryName(from: remote) }
        }
    }
    @Published private(set) var name = ""
    @Published private(set) var location: URL
    @Published private(set) var isWorking = false
    @Published private(set) var progress: CloneProgress?
    @Published private(set) var errorMessage: String?

    var onFinish: ((URL) -> Void)?
    var onClose: (() -> Void)?

    var displayLocation: String {
        (location.path as NSString).abbreviatingWithTildeInPath
    }

    var canSubmit: Bool {
        !isWorking && isNameValid && (mode == .create || !trimmedRemote.isEmpty)
    }

    var note: String? {
        guard !trimmedName.isEmpty else { return nil }
        guard isNameValid else { return "The name cannot contain a slash." }

        let path = (destination.path as NSString).abbreviatingWithTildeInPath
        if mode == .create, FileManager.default.fileExists(atPath: destination.path),
           !service.isEmptyDirectory(destination) {
            return "\(path) already exists. Git keeps its files and shows them as changes."
        }
        return "The repository goes into \(path)."
    }

    // MARK: - Initializer -

    init(mode: RepositorySetupMode, location: URL, service: RepositorySetupService) {
        self.mode = mode
        self.location = location
        self.service = service
    }
}

// MARK: - Public methods -

extension RepositorySetupViewModel {
    func editName(_ newName: String) {
        // Text fields also write back the value they already show.
        guard newName != name else { return }
        name = newName
        hasEditedName = !newName.isEmpty
    }

    func chooseLocation() {
        RepositoryOpenPanel.present(message: "Choose the folder that will contain the repository.",
                                    prompt: "Choose",
                                    startingAt: location) { [weak self] in self?.location = $0 }
    }

    func submit() {
        guard canSubmit else { return }
        let destination = destination
        isWorking = true
        errorMessage = nil

        setupTask = Task {
            do {
                switch mode {
                case .create:
                    try await service.create(at: destination)
                case .clone:
                    try await service.clone(from: trimmedRemote, to: destination) { progress in
                        DispatchQueue.main.async { self.update(progress) }
                    }
                }
                onFinish?(destination)
            } catch is CancellationError {
            } catch {
                errorMessage = error.localizedDescription
            }
            isWorking = false
            progress = nil
        }
    }

    /// Stops a running clone and keeps the form open. Closes the form when nothing is running.
    func cancel() {
        if isWorking {
            setupTask?.cancel()
        } else {
            onClose?()
        }
    }
}

// MARK: - Private methods -

private extension RepositorySetupViewModel {
    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var trimmedRemote: String { remote.trimmingCharacters(in: .whitespacesAndNewlines) }
    var destination: URL { location.appendingPathComponent(trimmedName, isDirectory: true) }

    var isNameValid: Bool {
        !["", ".", ".."].contains(trimmedName) && !trimmedName.contains("/")
    }

    func update(_ progress: CloneProgress) {
        guard isWorking else { return }
        self.progress = progress
    }
}
