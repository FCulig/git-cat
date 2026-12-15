//
//  ChangesListView.swift
//  GitCat
//
//  Created by Filip Čulig on 24.10.2026..
//

import SwiftUI

// MARK: - ChangesListView -

struct ChangesListView: View {
    static let width: CGFloat = 360

    @ObservedObject private var viewModel: WorkingCopyViewModel
    @FocusState private var isFileListFocused: Bool

    // MARK: - Initializer -

    init(viewModel: WorkingCopyViewModel) {
        self.viewModel = viewModel
    }

    // MARK: - Body -

    var body: some View {
        VStack(spacing: 0) {
            title
            files

            Rectangle()
                .fill(AppColor.line)
                .frame(height: 1)

            commitMessage
        }
        .frame(width: Self.width)
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(AppColor.line)
                .frame(width: 1)
        }
    }
}

// MARK: - Title -

private extension ChangesListView {
    var title: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Changes")
                .font(.system(size: 34, weight: .bold))
                .tracking(-0.85)
                .foregroundStyle(AppColor.primaryText)

            Text(viewModel.changesSubtitle)
                .font(.system(size: 13))
                .foregroundStyle(AppColor.secondaryText)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 36)
        .padding(.horizontal, 28)
        .padding(.bottom, 20)
    }
}

// MARK: - Files -

private extension ChangesListView {
    var files: some View {
        ScrollViewReader { proxy in
            fileList
                .onChange(of: viewModel.selectedFile?.id) { _, id in
                    guard let id else { return }
                    proxy.scrollTo(id)
                }
        }
        .frame(maxHeight: .infinity)
        .focusable()
        .focusEffectDisabled()
        .focused($isFileListFocused)
        // Not onMoveCommand, which isn't sent while Shift is held.
        .onKeyPress(keys: [.upArrow, .downArrow]) { press in
            viewModel.moveSelection(by: press.key == .upArrow ? -1 : 1, extending: press.modifiers.contains(.shift))
            return .handled
        }
    }

    var fileList: some View {
        ScrollView {
            VStack(spacing: 28) {
                if !viewModel.stagedFiles.isEmpty {
                    section(title: "Staged · \(viewModel.stagedFiles.count)",
                            actionTitle: "Unstage All",
                            action: viewModel.unstageAll,
                            files: viewModel.stagedFiles)
                }

                if !viewModel.unstagedFiles.isEmpty {
                    section(title: "Unstaged · \(viewModel.unstagedFiles.count)",
                            actionTitle: "Stage All",
                            action: viewModel.stageAll,
                            files: viewModel.unstagedFiles)
                }

                if viewModel.isClean {
                    Text("No local changes.")
                        .font(.system(size: 13))
                        .foregroundStyle(AppColor.tertiaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 16)
        }
    }

    func section(title: String, actionTitle: String, action: @escaping () -> Void, files: [ChangedFile]) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppColor.secondaryText)

                Spacer()

                Button(actionTitle, action: action)
                    .buttonStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(AppColor.accent)
            }
            .padding(.bottom, 10)

            ForEach(files) { file in
                let actionFiles = viewModel.actionFiles(for: file)
                ChangedFileRowView(file: file, isSelected: viewModel.isSelected(file))
                    // Selection reaches past the list's padding.
                    .padding(.horizontal, -10)
                    .id(file.id)
                    .onTapGesture(count: 2) { viewModel.toggleStage(viewModel.actionFiles(for: file)) }
                    .simultaneousGesture(TapGesture().onEnded {
                        isFileListFocused = true
                        viewModel.select(file, modifiers: NSEvent.modifierFlags)
                    })
                    .contextMenu {
                        Button("\(file.isStaged ? "Unstage" : "Stage")\(countSuffix(actionFiles))") {
                            viewModel.toggleStage(actionFiles)
                        }
                        Divider()
                        Button("Discard Changes\(countSuffix(actionFiles))…") { viewModel.requestDiscard(actionFiles) }
                    }
                    .transition(.opacity.combined(with: .offset(y: 8)))
            }
        }
    }

    func countSuffix(_ files: [ChangedFile]) -> String {
        files.count > 1 ? " \(files.count) Files" : ""
    }
}

// MARK: - Commit message -

private extension ChangesListView {
    var commitMessage: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Summary (required)", text: $viewModel.summary)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppColor.primaryText)
                .commitFieldStyle()

            TextField("Description (optional)", text: $viewModel.commitDescription, axis: .vertical)
                .font(.system(size: 13))
                .lineSpacing(3)
                .foregroundStyle(AppColor.secondaryText)
                .lineLimit(3, reservesSpace: true)
                .commitFieldStyle()

            HStack {
                Toggle(isOn: $viewModel.pushesAfterCommit) {
                    Text("Push to \(viewModel.remoteName)")
                        .font(.system(size: 12))
                        .foregroundStyle(AppColor.secondaryText)
                }
                .toggleStyle(CheckboxToggleStyle())
                .fixedSize()

                Spacer()

                Button(viewModel.commitTitle, action: viewModel.commit)
                    .buttonStyle(PrimaryPillButtonStyle())
                    .disabled(!viewModel.canCommit)
                    .keyboardShortcut(.return, modifiers: .command)
            }
            .padding(.top, 8)
        }
        .textFieldStyle(.plain)
        .padding(.top, 20)
        .padding(.horizontal, 28)
        .padding(.bottom, 24)
    }
}

private extension View {
    func commitFieldStyle() -> some View {
        padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(AppColor.secondaryBackground, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppColor.line))
    }
}
