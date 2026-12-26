//
//  SidebarView.swift
//  GitCat
//
//  Created by Filip Čulig on 24.10.2026..
//

import SwiftUI

// MARK: - SidebarView -
struct SidebarView: View {
    // TODO: Make the sidebar resizable.
    static let width: CGFloat = 232

    @ObservedObject private var viewModel: SidebarViewModel
    @State private var isShowingRepositorySwitcher = false
    @State private var isEditButtonHovered = false

    // MARK: - Initializer -

    init(viewModel: SidebarViewModel) {
        self.viewModel = viewModel
    }

    // MARK: - Body -

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            titleBar
                .padding(.horizontal, 12)
            repository
                .padding(.horizontal, 12)

            List {
                workspace
                branches
                remotes
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
        }
        .font(.system(size: 13))
        .foregroundStyle(AppColor.primaryText)
        .frame(width: Self.width)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(AppColor.secondaryBackground)
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(AppColor.line)
                .frame(width: 1)
        }
    }
}

// MARK: - Header -

private extension SidebarView {
    /// Row shared with the window's traffic lights.
    var titleBar: some View {
        HStack {
            Spacer()

            Image(.catGlyph)
                .resizable()
                .scaledToFit()
                .frame(width: 20)
                .foregroundStyle(AppColor.tertiaryText)
                .help("git cat")
        }
        .padding(.horizontal, 6)
        .frame(height: 28)
        .padding(.top, 10)
        .background(TitleBarDoubleClickArea())
    }

    var repository: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(viewModel.repositoryName)
                    .font(.system(size: 15, weight: .semibold))
                    .tracking(-0.15)

                editRepositoryButton
            }

            Text(viewModel.repositoryPath)
                .font(.system(size: 11))
                .foregroundStyle(AppColor.tertiaryText)
                .truncationMode(.middle)
        }
        .lineLimit(1)
        .padding(.horizontal, 8)
    }

    var editRepositoryButton: some View {
        Button {
            isShowingRepositorySwitcher.toggle()
        } label: {
            Image(.pencil)
                .resizable()
                .scaledToFit()
                .frame(width: 12)
                .frame(width: 22, height: 22)
                .foregroundStyle(isEditButtonHovered || isShowingRepositorySwitcher
                                 ? AppColor.primaryText
                                 : AppColor.tertiaryText)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isEditButtonHovered || isShowingRepositorySwitcher ? AppColor.line : .clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isEditButtonHovered = $0 }
        .help("Switch Repository")
        .popover(isPresented: $isShowingRepositorySwitcher, arrowEdge: .bottom) {
            RepositorySwitcherView(repositories: viewModel.otherRepositories) { repository in
                isShowingRepositorySwitcher = false
                viewModel.open(repository)
            } onChooseRepository: {
                isShowingRepositorySwitcher = false
                viewModel.chooseRepository()
            } onSetUpRepository: { mode in
                isShowingRepositorySwitcher = false
                viewModel.setUpRepository(mode)
            }
        }
    }
}

// MARK: - Sections -

private extension SidebarView {
    var workspace: some View {
        SidebarSection("Workspace") {
            ForEach(SidebarItem.allCases) { item in
                let isSelected = item == viewModel.selectedItem

                SidebarRow(isSelected: isSelected) {
                    Text(item.title)
                        .fontWeight(isSelected ? .medium : .regular)
                } accessory: {
                    if let count = viewModel.count(for: item) {
                        Text("\(count)")
                            .monospacedDigit()
                            .foregroundStyle(AppColor.tertiaryText)
                    }
                }
                .onTapGesture { viewModel.select(item) }
                .help(item.isAvailable ? "" : "Coming soon")
            }
        }
    }

    var branches: some View {
        SidebarSection("Branches") {
            ForEach(viewModel.branches, id: \.self) { branch in
                let isCurrent = branch == viewModel.currentBranch

                SidebarRow {
                    Text(branch)
                        .fontWeight(isCurrent ? .semibold : .regular)
                        .foregroundStyle(isCurrent ? AppColor.primaryText : AppColor.secondaryText)
                        .truncationMode(.middle)
                } accessory: {
                    if isCurrent {
                        Text("Current")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(AppColor.accent)
                    }
                }
                .help(branch)
            }

            if viewModel.currentBranch == nil {
                SidebarRow {
                    Text("Detached HEAD")
                        .fontWeight(.semibold)
                }
            }
        }
    }

    var remotes: some View {
        SidebarSection("Remotes") {
            ForEach(viewModel.remotes, id: \.self) { remote in
                SidebarRow {
                    Text(remote)
                        .foregroundStyle(AppColor.secondaryText)
                }
            }

            if viewModel.remotes.isEmpty {
                Button(action: viewModel.addRemote) {
                    SidebarRow {
                        Text("Add Remote…")
                            .foregroundStyle(AppColor.accent)
                    }
                }
                .buttonStyle(.plain)
                .listRowInsets(.sidebarRow)
                .listRowBackground(Color.clear)
            }
        }
    }
}
