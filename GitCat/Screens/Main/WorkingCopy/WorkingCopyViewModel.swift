//
//  WorkingCopyViewModel.swift
//  GitCat
//
//  Created by Filip Čulig on 24.10.2026..
//

import Combine
import SwiftUI

// MARK: - WorkingCopyOperation -

enum WorkingCopyOperation {
    case fetch
    case pull
    case push
    case commit
}

// MARK: - SyncError -

struct SyncError: Equatable {
    let title: String
    let message: String
}

// MARK: - WorkingCopyViewModel -

@MainActor
final class WorkingCopyViewModel: ObservableObject {
    // MARK: - Private properties -

    private static let toastDuration: Duration = .seconds(2.6)
    private static let listAnimation = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.38)
    private let gitService: GitService
    private var cancellables: Set<AnyCancellable> = []
    private var toastTask: Task<Void, Never>?
    private var selectionAnchor: ChangedFile?

    // MARK: - Public properties -

    /// `nil` on a detached HEAD.
    @Published private(set) var branchName: String?
    @Published private(set) var stagedFiles: [ChangedFile] = []
    @Published private(set) var unstagedFiles: [ChangedFile] = []
    @Published private(set) var upstream: UpstreamStatus?
    @Published private(set) var remotes: [String] = []
    @Published private(set) var lastCommit: CommitSummary?
    @Published private(set) var selectedFile: ChangedFile?
    @Published private(set) var selectedFiles: [ChangedFile] = []
    @Published private(set) var diffViewModel: DiffViewModel?
    @Published private(set) var operation: WorkingCopyOperation?
    @Published private(set) var toast: String?
    @Published var syncError: SyncError?
    @Published var summary = ""
    @Published var pushesAfterCommit = false
    @Published var filesToDiscard: [ChangedFile] = []

    var onAddRemote: (() -> Void)?

    // MARK: - Initializer -

    init(gitService: GitService) {
        self.gitService = gitService

        subscribeToRepository()
    }
}

// MARK: - Labels -

extension WorkingCopyViewModel {
    var branchTitle: String {
        branchName ?? "Detached HEAD"
    }

    /// A branch created from another, e.g. `origin/main`, tracks that one until it's published under its own name.
    private var publishedUpstream: UpstreamStatus? {
        upstream.flatMap { $0.branch == branchName ? $0 : nil }
    }

    var remoteName: String {
        upstream?.remote ?? (remotes.contains("origin") ? "origin" : remotes.first ?? "origin")
    }

    var hasRemote: Bool {
        !remotes.isEmpty
    }

    var syncTitle: String {
        guard let upstream = publishedUpstream else {
            return remotes.isEmpty ? "No remote" : "Not published to \(remoteName)"
        }
        switch (upstream.ahead, upstream.behind) {
        case (0, 0): return "Up to date with \(upstream.remote)"
        case (let ahead, 0): return "\(ahead) ahead of \(upstream.remote)"
        case (0, let behind): return "\(behind) behind \(upstream.remote)"
        case (let ahead, let behind): return "\(ahead) ahead, \(behind) behind \(upstream.remote)"
        }
    }

    var commitsToPush: Int {
        publishedUpstream?.ahead ?? 0
    }

    var pushTitle: String {
        operation == .push ? "Pushing…" : (commitsToPush > 0 ? "Push \(commitsToPush)" : "Push")
    }

    var fetchTitle: String {
        operation == .fetch ? "Fetching…" : "Fetch"
    }

    var pullTitle: String {
        operation == .pull ? "Pulling…" : "Pull"
    }

    var pushDestination: String {
        publishedUpstream?.name ?? "\(remoteName)/\(branchTitle)"
    }

    var changedFileCount: Int {
        Set((stagedFiles + unstagedFiles).map(\.path)).count
    }

    var isClean: Bool {
        stagedFiles.isEmpty && unstagedFiles.isEmpty
    }

    var changesSubtitle: String {
        guard !isClean else { return "Nothing to commit" }
        return "\(changedFileCount) file\(changedFileCount == 1 ? "" : "s") changed on \(branchTitle)"
    }

    var canCommit: Bool {
        !stagedFiles.isEmpty && !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && operation == nil
    }

    var commitTitle: String {
        let action = pushesAfterCommit && hasRemote ? "Commit & Push" : "Commit"
        guard !stagedFiles.isEmpty else { return action }
        return "\(action) \(stagedFiles.count) File\(stagedFiles.count == 1 ? "" : "s")"
    }

    var cleanSubtitle: String {
        guard let lastCommit else { return "No commits yet" }
        return "Last commit \(lastCommit.hash) — \(lastCommit.message)"
    }

    var pushCommitsTitle: String {
        "Push \(commitsToPush) commit\(commitsToPush == 1 ? "" : "s") to \(remoteName)"
    }

    var discardTitle: String {
        guard let file = filesToDiscard.first else { return "" }
        return filesToDiscard.count == 1
            ? "Discard changes to \(file.name)?"
            : "Discard changes to \(filesToDiscard.count) files?"
    }

    var discardMessage: String {
        filesToDiscard.first?.isStaged == true
            ? "Staged changes and any changes made since staging them will be lost. This can't be undone."
            : "Unstaged changes will be lost. This can't be undone."
    }

    var fetchedMessage: String {
        guard let upstream else { return "Fetched from \(remoteName)" }
        switch upstream.behind {
        case 0: return "Up to date with \(upstream.remote)"
        case 1: return "1 new commit on \(upstream.remote)"
        default: return "\(upstream.behind) new commits on \(upstream.remote)"
        }
    }
}

// MARK: - Availability of fetch, pull and push -

extension WorkingCopyViewModel {
    var fetchUnavailableReason: String? {
        syncUnavailableReason
    }

    var pullUnavailableReason: String? {
        if let syncUnavailableReason { return syncUnavailableReason }
        guard let branchName else { return "No branch is checked out. Check out a branch to pull." }
        guard let upstream else { return "\(branchName) has no remote branch to pull from." }
        guard upstream.behind > 0 else {
            return "There is nothing to pull from \(upstream.name). Fetch to check for new commits."
        }
        return upstream.ahead > 0 ? divergedReason(upstream) : nil
    }

    var pushUnavailableReason: String? {
        if let syncUnavailableReason { return syncUnavailableReason }
        guard branchName != nil else { return "No branch is checked out. Check out a branch to push." }
        guard lastCommit != nil else { return "There are no commits to push." }
        guard let upstream = publishedUpstream else { return nil }
        guard upstream.ahead > 0 else { return "There are no new commits to push to \(upstream.name)." }
        return upstream.behind > 0 ? divergedReason(upstream) : nil
    }

    var fetchHelp: String {
        fetchUnavailableReason ?? "Check \(remoteName) for new commits"
    }

    var pullHelp: String {
        pullUnavailableReason ?? "Pull new commits from \(upstream?.name ?? remoteName)"
    }

    var pushHelp: String {
        pushUnavailableReason ?? (publishedUpstream == nil ? "Publish \(branchTitle) to \(remoteName)"
                                                           : "Push commits to \(pushDestination)")
    }

    private var syncUnavailableReason: String? {
        if !hasRemote { return "This repository has no remote. Add a remote first." }
        return operation == nil ? nil : "Wait until the current operation is complete."
    }

    private func divergedReason(_ upstream: UpstreamStatus) -> String {
        "\(branchTitle) and \(upstream.name) have different commits. Merge or rebase in a terminal first."
    }
}

// MARK: - Public methods -

extension WorkingCopyViewModel {
    func isSelected(_ file: ChangedFile) -> Bool {
        selectedFiles.contains { $0.id == file.id }
    }

    func select(_ file: ChangedFile, modifiers: NSEvent.ModifierFlags = []) {
        if modifiers.contains(.shift) {
            extendSelection(to: file)
        } else if modifiers.contains(.command) {
            toggleSelection(of: file)
        } else {
            selectionAnchor = file
            setSelection([file], focusing: file)
        }
    }

    func moveSelection(by offset: Int, extending: Bool = false) {
        let allFiles = stagedFiles + unstagedFiles
        guard let selectedFile else {
            allFiles.first.map { select($0) }
            return
        }
        let files = extending ? (selectedFile.isStaged ? stagedFiles : unstagedFiles) : allFiles
        guard let index = files.firstIndex(where: { $0.id == selectedFile.id }),
              files.indices.contains(index + offset) else { return }

        let file = files[index + offset]
        if extending {
            extendSelection(to: file)
        } else {
            select(file)
        }
    }

    func selectAllInSection() {
        guard let file = selectedFile ?? stagedFiles.first ?? unstagedFiles.first else { return }
        selectionAnchor = selectionAnchor ?? file
        setSelection(file.isStaged ? stagedFiles : unstagedFiles, focusing: file)
    }

    /// Returns `false` when none of the files are on the other side of the index, e.g. when dropped onto their own
    /// section.
    func move(fileIDs: [String], toStaged staged: Bool) -> Bool {
        let ids = Set(fileIDs)
        let files = (staged ? unstagedFiles : stagedFiles).filter { ids.contains($0.id) }
        guard !files.isEmpty else { return false }
        toggleStage(files)
        return true
    }

    func refresh() async {
        let files = stagedFiles + unstagedFiles
        await gitService.refresh()
        // A changed list reloads the diffs by itself. An unchanged one isn't republished, but the contents of the
        // selected files may still have changed.
        guard stagedFiles + unstagedFiles == files, let diffViewModel else { return }
        diffViewModel.reload(files: selectedFiles)
    }

    func actionFiles(for file: ChangedFile) -> [ChangedFile] {
        isSelected(file) ? selectedFiles : [file]
    }

    func toggleStage(_ files: [ChangedFile]) {
        guard let first = files.first else { return }
        if first.isStaged {
            perform { [gitService] in try await gitService.unstage(files) }
        } else {
            perform { [gitService] in try await gitService.stage(files) }
        }
    }

    func toggleStageOfSelectedFiles() {
        toggleStage(selectedFiles)
    }

    func stageAll() {
        let files = unstagedFiles
        perform { [gitService] in try await gitService.stage(files) }
    }

    func unstageAll() {
        let files = stagedFiles
        perform { [gitService] in try await gitService.unstage(files) }
    }

    func requestDiscard(_ files: [ChangedFile]) {
        filesToDiscard = files
    }

    func requestDiscardOfSelectedFiles() {
        filesToDiscard = selectedFiles
    }

    func discardRequestedFiles() {
        let files = filesToDiscard
        filesToDiscard = []
        perform(successMessage: { _ in "Changes discarded" }) { [gitService] in try await gitService.discard(files) }
    }

    func commit() {
        guard canCommit else { return }
        let summary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        let pushes = pushesAfterCommit && hasRemote

        perform(.commit, successMessage: { viewModel in
            viewModel.summary = ""
            // Pushing shows its own toast once it's done.
            if pushes {
                viewModel.push()
                return nil
            }
            return "Committed \(viewModel.lastCommit?.hash ?? "") to \(viewModel.branchTitle)"
        }) { [gitService] in
            try await gitService.commit(message: summary)
        }
    }

    func addRemote() {
        onAddRemote?()
    }

    func fetch() {
        perform(.fetch, successMessage: { $0.fetchedMessage }) { [gitService] in
            try await gitService.fetch()
        }
    }

    func pull() {
        perform(.pull, successMessage: { "Pulled from \($0.remoteName)" }) { [gitService] in
            try await gitService.pull()
        }
    }

    func push() {
        perform(.push, successMessage: { "Pushed to \($0.pushDestination)" }) { [gitService] in
            try await gitService.push()
        }
    }
}

// MARK: - Private methods -

private extension WorkingCopyViewModel {
    func subscribeToRepository() {
        gitService.changedFiles
            .removeDuplicates()
            .sink { [weak self] in self?.update(files: $0) }
            .store(in: &cancellables)

        gitService.currentBranch
            .sink { [weak self] in self?.branchName = $0 }
            .store(in: &cancellables)

        gitService.upstream
            .sink { [weak self] in self?.upstream = $0 }
            .store(in: &cancellables)

        gitService.remotes
            .sink { [weak self] in self?.remotes = $0 }
            .store(in: &cancellables)

        gitService.history
            .sink { [weak self] in self?.lastCommit = $0.lastCommit }
            .store(in: &cancellables)
    }

    func update(files: [ChangedFile]) {
        let previousFile = selectedFile
        let previousList = previousFile?.isStaged == true ? stagedFiles : unstagedFiles

        withAnimation(Self.listAnimation) {
            stagedFiles = files.filter(\.isStaged)
            unstagedFiles = files.filter { !$0.isStaged }
        }

        // When files are staged, unstaged or discarded, the next file in the same list gets selected. Once that list
        // is empty, the files stay selected on their new side of the index.
        let allFiles = stagedFiles + unstagedFiles
        let nextFile = previousFile.flatMap { previous in
            allFiles.first { $0.id == previous.id }
                ?? neighbor(of: previous, in: previousList, remaining: previous.isStaged ? stagedFiles : unstagedFiles)
                ?? allFiles.first { $0.path == previous.path }
        } ?? allFiles.first

        let remainingSelection = selectedFiles.compactMap { selected in allFiles.first { $0.id == selected.id } }
        guard let nextFile else {
            setSelection([], focusing: nil)
            return
        }
        if nextFile.id == previousFile?.id {
            setSelection(remainingSelection, focusing: nextFile, reloadsDiffs: true)
        } else if nextFile.path == previousFile?.path {
            let movedPaths = Set(selectedFiles.map(\.path))
            selectionAnchor = nextFile
            setSelection(allFiles.filter { $0.isStaged == nextFile.isStaged && movedPaths.contains($0.path) },
                         focusing: nextFile)
        } else {
            selectionAnchor = nextFile
            setSelection([nextFile], focusing: nextFile)
        }
    }

    func extendSelection(to file: ChangedFile) {
        let files = file.isStaged ? stagedFiles : unstagedFiles
        guard let anchor = selectionAnchor,
              let anchorIndex = files.firstIndex(where: { $0.id == anchor.id }),
              let index = files.firstIndex(where: { $0.id == file.id }) else {
            select(file)
            return
        }
        setSelection(Array(files[min(anchorIndex, index)...max(anchorIndex, index)]), focusing: file)
    }

    func toggleSelection(of file: ChangedFile) {
        guard selectedFiles.first?.isStaged == file.isStaged else {
            select(file)
            return
        }
        guard isSelected(file) else {
            selectionAnchor = file
            setSelection(selectedFiles + [file], focusing: file)
            return
        }

        let remaining = selectedFiles.filter { $0.id != file.id }
        guard let last = remaining.last else { return }
        setSelection(remaining, focusing: file.id == selectedFile?.id ? last : selectedFile ?? last)
    }

    func setSelection(_ files: [ChangedFile], focusing file: ChangedFile?, reloadsDiffs: Bool = false) {
        // Diffs are shown in the list's order, not in the order the files were clicked.
        let ids = Set(files.map(\.id))
        let files = (stagedFiles + unstagedFiles).filter { ids.contains($0.id) }
        let hasChanged = files.map(\.id) != selectedFiles.map(\.id)
        selectedFiles = files
        selectedFile = file

        guard !files.isEmpty else {
            diffViewModel = nil
            return
        }
        if let diffViewModel, files.contains(where: diffViewModel.contains) {
            if hasChanged || reloadsDiffs {
                diffViewModel.reload(files: files)
            }
        } else {
            diffViewModel = DiffViewModel(files: files, gitService: gitService)
        }
    }

    /// File that followed the given one in the list it was in, or preceded it when it was last, that's still in the list.
    func neighbor(of file: ChangedFile, in previousFiles: [ChangedFile], remaining files: [ChangedFile]) -> ChangedFile? {
        guard let index = previousFiles.firstIndex(where: { $0.id == file.id }) else { return nil }
        let candidates = Array(previousFiles[(index + 1)...]) + previousFiles[..<index].reversed()
        return candidates.lazy
            .compactMap { candidate in files.first { $0.id == candidate.id } }
            .first
    }

    /// Runs the work, then shows the success message or the error in a toast.
    /// - Parameters:
    ///   - operation: Shown as running while the work runs. Nothing happens when another operation is running.
    ///   - successMessage: Called once the work succeeded. Returns the toast to show, if any.
    func perform(_ operation: WorkingCopyOperation? = nil,
                 successMessage: ((WorkingCopyViewModel) -> String?)? = nil,
                 work: @escaping @MainActor () async throws -> Void) {
        if let operation {
            guard self.operation == nil else { return }
            self.operation = operation
        }

        Task { [weak self] in
            do {
                try await work()
                guard let self else { return }
                if operation != nil { self.operation = nil }
                if let message = successMessage?(self) {
                    showToast(message)
                }
            } catch {
                guard let self else { return }
                if operation != nil { self.operation = nil }
                show(error, from: operation)
            }
        }
    }

    func show(_ error: Error, from operation: WorkingCopyOperation?) {
        let title: String
        switch operation {
        case .fetch: title = "Could not fetch from \(remoteName)"
        case .pull: title = "Could not pull from \(remoteName)"
        case .push: title = "Could not push to \(remoteName)"
        case .commit, nil:
            showToast(error.localizedDescription)
            return
        }
        syncError = SyncError(title: title, message: (error as? GitError)?.syncMessage ?? error.localizedDescription)
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(.spring(response: 0.42, dampingFraction: 0.7)) { toast = message }

        toastTask = Task { [weak self] in
            try? await Task.sleep(for: Self.toastDuration)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { self?.toast = nil }
        }
    }
}
