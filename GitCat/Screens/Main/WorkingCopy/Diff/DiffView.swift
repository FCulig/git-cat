//
//  DiffView.swift
//  GitCat
//
//  Created by Filip Čulig on 24.10.2026..
//

import SwiftUI

// MARK: - DiffView -

struct DiffView: View {
    private static let lineHeight: CGFloat = 22
    private static let numberColumnWidth: CGFloat = 52
    private static let signColumnWidth: CGFloat = 24
    private static let textTrailingPadding: CGFloat = 24
    private static let fontSize: CGFloat = 12
    private static let characterWidth = ("0" as NSString)
        .size(withAttributes: [.font: NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)])
        .width
    private static let fileSpacing: CGFloat = 32

    @ObservedObject private var viewModel: DiffViewModel
    @State private var isDiscardHovered = false
    @State private var linesHeight: CGFloat = 0

    private let onToggleStage: () -> Void
    private let onDiscard: () -> Void

    // MARK: - Initializer -

    init(viewModel: DiffViewModel, onToggleStage: @escaping () -> Void, onDiscard: @escaping () -> Void) {
        self.viewModel = viewModel
        self.onToggleStage = onToggleStage
        self.onDiscard = onDiscard
    }

    // MARK: - Body -

    var body: some View {
        VStack(spacing: 0) {
            header
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Header -

private extension DiffView {
    var header: some View {
        HStack(alignment: .bottom, spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                Text(viewModel.statusTitle)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(viewModel.singleDiff?.file.status.color ?? AppColor.secondaryText)

                Text(viewModel.title)
                    .font(.system(size: 28, weight: .semibold))
                    .tracking(-0.56)
                    .foregroundStyle(AppColor.primaryText)
                    .truncationMode(.middle)

                Text(viewModel.subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(AppColor.secondaryText)
                    .truncationMode(viewModel.singleDiff == nil ? .tail : .head)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 20) {
                Button("Discard\(countSuffix)", action: onDiscard)
                    .buttonStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(isDiscardHovered ? AppColor.removedText : AppColor.secondaryText)
                    .onHover { isDiscardHovered = $0 }

                if viewModel.isStaged {
                    Button("Unstage\(countSuffix)", action: onToggleStage)
                        .buttonStyle(PlainPillButtonStyle())
                } else {
                    Button("Stage\(countSuffix)", action: onToggleStage)
                        .buttonStyle(PrimaryPillButtonStyle())
                }
            }
            .fixedSize()
        }
        .padding(.top, 36)
        .padding(.horizontal, 40)
        .padding(.bottom, 24)
    }

    var countSuffix: String {
        viewModel.diffs.count > 1 ? " \(viewModel.diffs.count) Files" : ""
    }
}

// MARK: - Content -

private extension DiffView {
    @ViewBuilder var content: some View {
        if let diff = viewModel.singleDiff, diff.isLoading, diff.lines.isEmpty {
            Color.clear
        } else {
            box
        }
    }

    var box: some View {
        boxContent
            .frame(maxWidth: .infinity)
            // On top, so pinned file headers don't cover it.
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(AppColor.line, lineWidth: 1)
            }
            .padding(.horizontal, 40)
            .padding(.bottom, 40)
            .frame(maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder var boxContent: some View {
        if let diff = viewModel.singleDiff, let errorMessage = diff.errorMessage {
            message(errorMessage)
        } else if let diff = viewModel.singleDiff, diff.isEmpty {
            message(diff.emptyMessage)
        } else {
            lines
        }
    }

    var lines: some View {
        GeometryReader { geometry in
            ScrollView([.vertical, .horizontal]) {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                    if let diff = viewModel.singleDiff {
                        ForEach(diff.lines, content: makeRow)
                    } else {
                        ForEach(viewModel.diffs) { diff in
                            Section {
                                fileContent(of: diff)
                            } header: {
                                ChangedFileRowView(file: diff.file, isSelected: false)
                                    .padding(.horizontal, 6)
                                    .background(AppColor.background)
                            }
                        }
                    }
                }
                .padding(.vertical, viewModel.singleDiff == nil ? 0 : 8)
                // A lazy stack is only as wide as the rows it has drawn, so the longest line sets the width. Line
                // backgrounds reach the right edge even when every line is short.
                .frame(width: max(geometry.size.width, linesWidth), alignment: .topLeading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { linesHeight = $0 }
            }
        }
        // The box hugs short diffs and scrolls long ones.
        .frame(maxHeight: linesHeight)
        .font(.system(size: Self.fontSize, design: .monospaced))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    var linesWidth: CGFloat {
        let textWidth = (CGFloat(viewModel.longestLineLength) * Self.characterWidth).rounded(.up)
        return Self.numberColumnWidth * 2 + Self.signColumnWidth + textWidth + Self.textTrailingPadding
    }

    func makeRow(for line: DiffLine) -> some View {
        HStack(spacing: 0) {
            lineNumber(line.oldNumber)
            lineNumber(line.newNumber)

            Text(sign(of: line))
                .foregroundStyle(line.kind == .added ? AppColor.addedText : AppColor.removedText)
                .frame(width: Self.signColumnWidth)

            Text(line.displayText)
                .foregroundStyle(line.kind == .hunk ? AppColor.tertiaryText : AppColor.primaryText)
                .fixedSize()
                .padding(.trailing, Self.textTrailingPadding)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, minHeight: Self.lineHeight, alignment: .leading)
        .background(background(of: line))
    }

    @ViewBuilder func fileContent(of diff: FileDiff) -> some View {
        if let errorMessage = diff.errorMessage {
            message(errorMessage)
        } else if diff.isEmpty {
            message(diff.emptyMessage)
        } else {
            // Line ids restart at 0 in every file, and the lazy stack mixes up rows that share an id.
            ForEach(diff.lines.map { FileLine(fileID: diff.id, line: $0) }) { makeRow(for: $0.line) }
        }
        Color.clear
            .frame(height: diff.id == viewModel.diffs.last?.id ? 8 : Self.fileSpacing)
    }

    func lineNumber(_ number: Int?) -> some View {
        Text(number.map(String.init) ?? "")
            .foregroundStyle(AppColor.tertiaryText)
            .opacity(0.7)
            .lineLimit(1)
            .padding(.trailing, 12)
            .frame(width: Self.numberColumnWidth, alignment: .trailing)
    }

    func message(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(AppColor.tertiaryText)
            .multilineTextAlignment(.center)
            .padding(24)
    }
}

// MARK: - Helpers -

private extension DiffView {
    func sign(of line: DiffLine) -> String {
        switch line.kind {
        case .added: "+"
        case .removed: "−"
        case .context, .hunk: ""
        }
    }

    func background(of line: DiffLine) -> Color {
        switch line.kind {
        case .hunk: AppColor.secondaryBackground
        case .added: AppColor.addedBackground
        case .removed: AppColor.removedBackground
        case .context: .clear
        }
    }
}

// MARK: - FileLine -

private struct FileLine: Identifiable {
    let fileID: String
    let line: DiffLine

    var id: String { "\(fileID)/\(line.id)" }
}
