//
//  RootViewModel.swift
//  GitCat
//
//  Created by Filip Čulig on 24.10.2026..
//

import OSLog
import SwiftUI

// MARK: - RootScreen -
enum RootScreen {
    case welcome
    case main
}

// MARK: - OpeningError -

/// Why opening a repository failed, shown in an alert on the welcome screen.
struct OpeningError {
    let repositoryName: String
    let message: String
}

// MARK: - RootViewModel -
@MainActor
final class RootViewModel: ObservableObject {
    // MARK: - Private properties -

    private static let workspacePathUserDefaultsKey = "WorkspacePath"
    /// Keeps the loader up long enough not to flash past on fast repositories.
    private static let minimumOpeningDuration: TimeInterval = 0.6
    /// Time the finished loader stays up, so "Done" and the resting cat can be seen.
    private static let lingerAfterOpening: TimeInterval = 0.3
    private let gitService: GitService
    private let fileService: FileService
    private let recentRepositoriesService: RecentRepositoriesService
    private let repositorySetupService: RepositorySetupService
    private let directorySelectionViewModel: DirectorySelectionViewModel
    private var activationRefreshTask: Task<Void, Never>?

    // MARK: - Public properties -

    @Published private(set) var screen: RootScreen = .welcome
    /// Set while a repository is being opened.
    @Published private(set) var opening: OpeningProgress?
    @Published private(set) var openingError: OpeningError?
    @Published private(set) var repositorySetup: RepositorySetupViewModel?
    /// Made anew for every opened repository, so nothing carries over from the previous one.
    @Published private(set) var mainViewModel: MainViewModel?

    let welcomeViewModel: WelcomeViewModel

    // MARK: - Initializer -

    init() {
        let shellService = ShellService()
        let fileService = FileService()
        let gitService = GitService(shellService: shellService)
        let recentRepositoriesService = RecentRepositoriesService(shellService: shellService, fileService: fileService)
        let directorySelectionViewModel = DirectorySelectionViewModel(fileService: fileService,
                                                                      gitService: gitService,
                                                                      recentRepositoriesService: recentRepositoriesService)
        self.gitService = gitService
        self.fileService = fileService
        self.recentRepositoriesService = recentRepositoriesService
        self.repositorySetupService = RepositorySetupService(shellService: shellService, fileService: fileService)
        self.directorySelectionViewModel = directorySelectionViewModel

        // Workspace selected before recents existed becomes the first recent repository.
        if recentRepositoriesService.currentRecents.isEmpty,
           let workspacePath = UserDefaults.standard.string(forKey: Self.workspacePathUserDefaultsKey),
           fileService.isGitRepository(at: workspacePath) {
            recentRepositoriesService.add(path: workspacePath)
        }

        recentRepositoriesService.refresh()
        welcomeViewModel = WelcomeViewModel(recentRepositoriesService: recentRepositoriesService, fileService: fileService)
        welcomeViewModel.onOpen = { [weak self] in self?.open(path: $0.path) }
        welcomeViewModel.onSetUpRepository = { [weak self] in self?.setUpRepository($0) }

        // Skip the welcome screen when the user asked to always open a repository at launch.
        if let autoOpenPath = recentRepositoriesService.autoOpenPath,
           let repository = recentRepositoriesService.currentRecents.first(where: { $0.path == autoOpenPath }) {
            open(path: repository.path)
        }
    }
}

// MARK: - Public methods -

extension RootViewModel {
    func open(path: String) {
        guard opening == nil else { return }
        guard fileService.isGitRepository(at: path) else {
            openingError = OpeningError(repositoryName: URL(fileURLWithPath: path).lastPathComponent,
                                        message: "Selected directory is not a git repository")
            return
        }

        let previousPath = UserDefaults.standard.string(forKey: Self.workspacePathUserDefaultsKey)
        let repository = recentRepositoriesService.add(path: path)
        UserDefaults.standard.setValue(repository.path, forKey: Self.workspacePathUserDefaultsKey)
        
        withAnimation(.easeOut(duration: 0.22)) {
            opening = OpeningProgress(repository: repository)
        }
        
        Task { @MainActor [weak self] in await self?.loadOpeningRepository(previousPath: previousPath) }
    }

    func chooseRepository() {
        RepositoryOpenPanel.present { [weak self] url in self?.open(path: url.path) }
    }
    
    /// Picks up changes made while the app was in the background, e.g. in an editor or a terminal.
    func refreshAfterActivation() {
        guard screen == .main, opening == nil, activationRefreshTask == nil,
              let workingCopyViewModel = mainViewModel?.workingCopyViewModel else { return }

        activationRefreshTask = Task { [weak self] in
            await workingCopyViewModel.refresh()
            self?.activationRefreshTask = nil
        }
    }

    func setUpRepository(_ mode: RepositorySetupMode) {
        guard opening == nil, repositorySetup == nil else { return }

        // New repositories usually go next to the others.
        let location = recentRepositoriesService.currentRecents.first
            .map { URL(fileURLWithPath: $0.path).deletingLastPathComponent() }
            ?? FileManager.default.homeDirectoryForCurrentUser
        let setup = RepositorySetupViewModel(mode: mode, location: location, service: repositorySetupService)
        setup.onFinish = { [weak self] url in
            self?.dismissRepositorySetup()
            self?.open(path: url.path)
        }
        setup.onClose = { [weak self] in self?.dismissRepositorySetup() }
        repositorySetup = setup
    }

    func dismissRepositorySetup() {
        repositorySetup = nil
    }

    func dismissOpeningError() {
        openingError = nil
    }
}

// MARK: - Private methods -

private extension RootViewModel {
    @MainActor func loadOpeningRepository(previousPath: String?) async {
        guard let repository = opening?.repository else { return }
        
        do {
            for step in GitRefreshStep.allCases {
                try await gitService.refresh(step)
                opening?.finish(step)
            }
        } catch {
            Logger.navigation.error("Couldn't open \(repository.path): \(error.localizedDescription)")
            // Stay on the current screen, so another repository can be picked.
            withAnimation(.easeOut(duration: 0.22)) { opening = nil }
            openingError = OpeningError(repositoryName: repository.name, message: error.localizedDescription)
            if screen == .main, let previousPath {
                UserDefaults.standard.setValue(previousPath, forKey: Self.workspacePathUserDefaultsKey)
                // Steps that ran before the failure published the failed repository's values.
                for step in GitRefreshStep.allCases { try? await gitService.refresh(step) }
            }
            return
        }
        guard let opening else { return }
        
        // Let the loader glide to 100%, but keep it up for at least the minimum duration.
        let shownFor = Date.now.timeIntervalSince(opening.startDate)
        let remaining = max(OpeningProgress.transitionDuration, Self.minimumOpeningDuration - shownFor)
        try? await Task.sleep(for: .seconds(remaining + Self.lingerAfterOpening))
        
        directorySelectionViewModel.isWorkspaceSelected = true
        if recentRepositoriesService.autoOpenPath != nil {
            recentRepositoriesService.autoOpenPath = repository.path
        }
        mainViewModel = makeMainViewModel()
        withAnimation(.easeInOut(duration: 0.3)) {
            screen = .main
            self.opening = nil
        }
    }

    func makeMainViewModel() -> MainViewModel {
        let mainViewModel = MainViewModel(gitService: gitService, recentRepositoriesService: recentRepositoriesService)
        mainViewModel.sidebarViewModel.onOpenRepository = { [weak self] in self?.open(path: $0) }
        mainViewModel.sidebarViewModel.onChooseRepository = { [weak self] in self?.chooseRepository() }
        mainViewModel.sidebarViewModel.onSetUpRepository = { [weak self] in self?.setUpRepository($0) }
        return mainViewModel
    }
}
