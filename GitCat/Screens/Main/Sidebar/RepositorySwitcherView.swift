//
//  RepositorySwitcherView.swift
//  GitCat
//
//  Created by Filip Čulig on 10.12.2026..
//

import SwiftUI

// MARK: - RepositorySwitcherView -
struct RepositorySwitcherView: View {
    let repositories: [RecentRepository]
    let onOpen: (RecentRepository) -> Void
    let onChooseRepository: () -> Void
    let onSetUpRepository: (RepositorySetupMode) -> Void

    @State private var hoveredPath: String?

    // MARK: - Body -

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Switch Repository")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(AppColor.tertiaryText)
                .padding(.top, 14)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)

            if repositories.isEmpty {
                Text("Other repositories you open will show up here.")
                    .font(.system(size: 13))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(AppColor.tertiaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
            } else {
                repositoryList
            }

            Rectangle()
                .fill(AppColor.line)
                .frame(height: 1)
                .padding(.top, 8)

            VStack(spacing: 8) {
                Button("Choose Repository…", action: onChooseRepository)

                HStack(spacing: 8) {
                    Button("New…") { onSetUpRepository(.create) }
                        .help("Create a new repository")
                    Button("Clone…") { onSetUpRepository(.clone) }
                        .help("Clone a repository from a URL")
                }
            }
            .buttonStyle(SecondaryPillButtonStyle())
            .padding(16)
        }
        .frame(width: Self.width)
    }

    private static let width: CGFloat = 320
}

// MARK: - Repository list -

private extension RepositorySwitcherView {
    var repositoryList: some View {
        TimelineView(.everyMinute) { context in
            VStack(spacing: 2) {
                ForEach(repositories) { repository in
                    RecentRepositoryRowView(repository: repository,
                                            isSelected: repository.path == hoveredPath,
                                            now: context.date)
                    .onHover { isHovered in
                        if isHovered {
                            hoveredPath = repository.path
                        } else if hoveredPath == repository.path {
                            hoveredPath = nil
                        }
                    }
                    .onTapGesture { onOpen(repository) }
                }
            }
            .padding(.horizontal, 10)
            .frame(width: Self.width)
        }
    }
}
