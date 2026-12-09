//
//  DiffViewModel.swift
//  GitCat
//
//  Created by Filip Čulig on 24.10.2026..
//

import Combine
import OSLog

// MARK: - FileDiff -

struct FileDiff: Identifiable {
    var file: ChangedFile
    var lines: [DiffLine] = [] {
        didSet { longestLineLength = lines.map(\.displayText.count).max() ?? 0 }
    }
    private(set) var longestLineLength = 0
    var isBinary = false
    var isLoading = true
    var errorMessage: String?

    var id: String { file.id }

    var statusTitle: String {
        file.status.title + (file.isStaged ? " · Staged" : "")
    }

    var directoryTitle: String {
        file.directory ?? "Repository root"
    }

    var isEmpty: Bool {
        !isLoading && errorMessage == nil && lines.isEmpty
    }

    var emptyMessage: String {
        if isBinary {
            return "Binary file, there are no lines to show."
        }
        if let originalPath = file.originalPath {
            return "\(file.status == .copied ? "Copied" : "Renamed") from \(originalPath), without changes to its contents."
        }
        if file.status == .new || file.status == .untracked {
            return "Empty file, there are no lines to show."
        }
        return "No changes to show."
    }

    var isUnexpectedlyEmpty: Bool {
        isEmpty && !isBinary && file.originalPath == nil && file.status != .new && file.status != .untracked
    }
}

// MARK: - DiffViewModel -
@MainActor
final class DiffViewModel: ObservableObject, Identifiable {
    // MARK: - Private properties -

    private let gitService: GitService
    private var loadingTasks: [Task<Void, Never>] = []

    // MARK: - Public properties -

    @Published private(set) var diffs: [FileDiff] = []

    var singleDiff: FileDiff? {
        diffs.count == 1 ? diffs.first : nil
    }

    var longestLineLength: Int {
        diffs.map(\.longestLineLength).max() ?? 0
    }

    var isStaged: Bool {
        diffs.first?.file.isStaged ?? false
    }

    var statusTitle: String {
        singleDiff?.statusTitle ?? (isStaged ? "Staged" : "Unstaged")
    }

    var title: String {
        singleDiff?.file.name ?? "\(diffs.count) Files"
    }

    var subtitle: String {
        singleDiff?.directoryTitle ?? diffs.map(\.file.name).joined(separator: ", ")
    }

    // MARK: - Initializer -

    init(files: [ChangedFile], gitService: GitService) {
        self.gitService = gitService

        reload(files: files)
    }
}

// MARK: - Public methods -

extension DiffViewModel {
    func contains(_ file: ChangedFile) -> Bool {
        diffs.contains { $0.id == file.id }
    }

    func reload(files: [ChangedFile]) {
        diffs = files.map { file in
            var diff = diffs.first { $0.id == file.id } ?? FileDiff(file: file)
            diff.file = file
            return diff
        }

        loadingTasks.forEach { $0.cancel() }
        loadingTasks = files.map { file in
            Task { [weak self, gitService] in
                do {
                    let diff = try await gitService.diff(for: file)
                    guard !Task.isCancelled else { return }
                    self?.update(file) {
                        $0.lines = diff.lines
                        $0.isBinary = diff.isBinary
                        $0.errorMessage = nil
                    }
                    // The file list is out of date, e.g. the file was staged outside the app. An unchanged list isn't
                    // republished, so this can't loop.
                    if self?.diffs.first(where: { $0.id == file.id })?.isUnexpectedlyEmpty == true {
                        try? await gitService.refresh(.status)
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                    Logger.git.error("Couldn't load diff of \(file.path): \(error.localizedDescription)")
                    self?.update(file) {
                        $0.lines = []
                        $0.errorMessage = error.localizedDescription
                    }
                }
            }
        }
    }
}

// MARK: - Private methods -

private extension DiffViewModel {
    func update(_ file: ChangedFile, _ change: (inout FileDiff) -> Void) {
        guard let index = diffs.firstIndex(where: { $0.id == file.id }) else { return }
        change(&diffs[index])
        diffs[index].isLoading = false
    }
}
