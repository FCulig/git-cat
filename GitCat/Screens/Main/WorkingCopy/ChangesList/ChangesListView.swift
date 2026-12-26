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
    @State private var dragSourceIsStaged: Bool?
    @State private var dropTargetIsStaged: Bool?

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
        .onCommand(#selector(NSText.selectAll(_:)), perform: viewModel.selectAllInSection)
    }

    var fileList: some View {
        ScrollView {
            VStack(spacing: 28) {
                if viewModel.isClean {
                    Text("No local changes.")
                        .font(.system(size: 13))
                        .foregroundStyle(AppColor.tertiaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    // Both sections show while either has files, so there's always somewhere to drop them.
                    section(isStaged: true)
                    section(isStaged: false)
                }
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 16)
        }
    }

    func section(isStaged: Bool) -> some View {
        let files = isStaged ? viewModel.stagedFiles : viewModel.unstagedFiles
        let isDropTarget = dropTargetIsStaged == isStaged && dragSourceIsStaged != isStaged

        return VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(isStaged ? "Staged" : "Unstaged") · \(files.count)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppColor.secondaryText)

                Spacer()

                if !files.isEmpty {
                    Button(isStaged ? "Unstage All" : "Stage All",
                           action: isStaged ? viewModel.unstageAll : viewModel.stageAll)
                        .buttonStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(AppColor.accent)
                }
            }
            .padding(.bottom, 10)

            ForEach(files) { file in
                row(for: file)
            }

            if files.isEmpty {
                emptySectionHint(isStaged: isStaged)
            }
        }
        .background {
            RoundedRectangle(cornerRadius: 8)
                .stroke(AppColor.accent, lineWidth: 1.5)
                .padding(.horizontal, -14)
                .padding(.vertical, -8)
                .opacity(isDropTarget ? 1 : 0)
                .animation(.easeOut(duration: 0.15), value: isDropTarget)
        }
        .dropDestination(for: String.self) { payloads, _ in
            dropTargetIsStaged = nil
            return viewModel.move(fileIDs: payloads.flatMap(Self.fileIDs(from:)), toStaged: isStaged)
        } isTargeted: { isTargeted in
            if isTargeted {
                dropTargetIsStaged = isStaged
            } else if dropTargetIsStaged == isStaged {
                dropTargetIsStaged = nil
            }
        }
    }

    func row(for file: ChangedFile) -> some View {
        let actionFiles = viewModel.actionFiles(for: file)
        return ChangedFileRowView(file: file, isSelected: viewModel.isSelected(file))
            // Selection reaches past the list's padding.
            .padding(.horizontal, -10)
            .id(file.id)
            .onTapGesture(count: 2) { viewModel.toggleStage(viewModel.actionFiles(for: file)) }
            .simultaneousGesture(TapGesture().onEnded {
                isFileListFocused = true
                viewModel.select(file, modifiers: NSEvent.modifierFlags)
            })
            .draggable(dragPayload(for: actionFiles)) {
                dragPreview(for: actionFiles)
            }
            .contextMenu {
                Button("\(file.isStaged ? "Unstage" : "Stage")\(countSuffix(actionFiles))") {
                    viewModel.toggleStage(actionFiles)
                }
                Divider()
                Button("Discard Changes\(countSuffix(actionFiles))…") { viewModel.requestDiscard(actionFiles) }
            }
            .transition(.opacity.combined(with: .offset(y: 8)))
    }

    func emptySectionHint(isStaged: Bool) -> some View {
        Text(isStaged ? "Drag files here to stage them." : "Drag files here to unstage them.")
            .font(.system(size: 12))
            .foregroundStyle(AppColor.tertiaryText)
            .frame(maxWidth: .infinity, minHeight: ChangedFileRowView.height, alignment: .leading)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(AppColor.line)
                    .frame(height: 1)
                    .padding(.horizontal, -10)
            }
    }

    func countSuffix(_ files: [ChangedFile]) -> String {
        files.count > 1 ? " \(files.count) Files" : ""
    }
}

// MARK: - Drag and drop -

private extension ChangesListView {
    /// Called once the drag starts. The IDs go in one string, since a row can only be dragged with a single item.
    func dragPayload(for files: [ChangedFile]) -> String {
        dragSourceIsStaged = files.first?.isStaged
        let data = (try? JSONEncoder().encode(files.map(\.id))) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    static func fileIDs(from payload: String) -> [String] {
        (try? JSONDecoder().decode([String].self, from: Data(payload.utf8))) ?? []
    }

    func dragPreview(for files: [ChangedFile]) -> some View {
        Text(files.count == 1 ? files[0].name : "\(files.count) Files")
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(AppColor.primaryText)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(AppColor.secondaryBackground, in: Capsule())
            .overlay(Capsule().stroke(AppColor.line))
    }
}

// MARK: - Commit message -

private extension ChangesListView {
    var commitMessage: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Summary (required)", text: $viewModel.summary, axis: .vertical)
                .font(.system(size: 13))
                .lineSpacing(3)
                .foregroundStyle(AppColor.primaryText)
                .lineLimit(4, reservesSpace: true)
                .commitFieldStyle()

            HStack {
                if viewModel.hasRemote {
                    Toggle(isOn: $viewModel.pushesAfterCommit) {
                        Text("Push to \(viewModel.remoteName)")
                            .font(.system(size: 12))
                            .foregroundStyle(AppColor.secondaryText)
                    }
                    .toggleStyle(CheckboxToggleStyle())
                    .fixedSize()
                }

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
