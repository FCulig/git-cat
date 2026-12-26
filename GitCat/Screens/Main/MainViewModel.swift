//
//  MainViewModel.swift
//  GitCat
//
//  Created by Filip Čulig on 27.09.2023..
//

import Combine

// MARK: - MainViewModel -
@MainActor
final class MainViewModel: ObservableObject {
    // MARK: - Public properties -
    
    let sidebarViewModel: SidebarViewModel
    let workingCopyViewModel: WorkingCopyViewModel
    @Published private(set) var addRemoteViewModel: AddRemoteViewModel?

    // MARK: - Private properties -

    private let gitService: GitService
    
    // MARK: - Initializer -
    
    init(gitService: GitService, recentRepositoriesService: RecentRepositoriesService) {
        self.gitService = gitService
        sidebarViewModel = SidebarViewModel(gitService: gitService, recentRepositoriesService: recentRepositoriesService)
        workingCopyViewModel = WorkingCopyViewModel(gitService: gitService)
        sidebarViewModel.onAddRemote = { [weak self] in self?.addRemote() }
        workingCopyViewModel.onAddRemote = { [weak self] in self?.addRemote() }
    }
}

// MARK: - Public methods -

extension MainViewModel {
    func addRemote() {
        let viewModel = AddRemoteViewModel(gitService: gitService)
        viewModel.onClose = { [weak self] in self?.dismissAddRemote() }
        addRemoteViewModel = viewModel
    }

    func dismissAddRemote() {
        addRemoteViewModel = nil
    }
}
