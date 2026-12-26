//
//  RepositorySetupView.swift
//  GitCat
//
//  Created by Filip Čulig on 26.12.2026..
//

import SwiftUI

// MARK: - RepositorySetupView -
struct RepositorySetupView: View {
    private enum Field {
        case remote
        case name
    }

    @ObservedObject private var viewModel: RepositorySetupViewModel
    @FocusState private var focusedField: Field?

    // MARK: - Initializer -

    init(viewModel: RepositorySetupViewModel) {
        self.viewModel = viewModel
    }

    // MARK: - Body -

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(viewModel.mode == .create ? "New Repository" : "Clone Repository")
                .font(.system(size: 17, weight: .semibold))

            form
                .disabled(viewModel.isWorking)

            // Constant height, so the buttons stay in place when the status changes.
            ZStack(alignment: .topLeading) {
                Color.clear
                status
            }
            .frame(height: 48)

            buttons
        }
        .font(.system(size: 13))
        .foregroundStyle(AppColor.primaryText)
        .padding(24)
        .frame(width: 460)
        .background(AppColor.background)
        .interactiveDismissDisabled(viewModel.isWorking)
        .onAppear { focusedField = viewModel.mode == .create ? .name : .remote }
    }
}

// MARK: - Sections -

private extension RepositorySetupView {
    var form: some View {
        VStack(alignment: .leading, spacing: 14) {
            if viewModel.mode == .clone {
                field("Repository URL") {
                    // A plain string literal is read as Markdown, which turns the URL into a blue link.
                    TextField("Repository URL",
                              text: $viewModel.remote,
                              prompt: Text(verbatim: "https://github.com/owner/repository.git"))
                        .focused($focusedField, equals: .remote)
                }
            }

            field("Name") {
                TextField("my-project", text: Binding(get: { viewModel.name }, set: viewModel.editName))
                    .focused($focusedField, equals: .name)
            }

            field("Location") {
                HStack {
                    Text(viewModel.displayLocation)
                        .foregroundStyle(AppColor.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(viewModel.displayLocation)

                    Spacer()

                    Button("Choose…", action: viewModel.chooseLocation)
                        .buttonStyle(PlainPillButtonStyle(size: .small))
                }
            }
        }
        .textFieldStyle(.roundedBorder)
        .autocorrectionDisabled()
    }

    @ViewBuilder var status: some View {
        if viewModel.isWorking {
            VStack(alignment: .leading, spacing: 6) {
                if let progress = viewModel.progress {
                    ProgressView(value: Double(progress.percentage), total: 100)
                    Text("\(progress.phase) \(progress.percentage)%")
                        .monospacedDigit()
                } else {
                    ProgressView()
                        .progressViewStyle(.linear)
                    Text(viewModel.mode == .create ? "Creating repository" : "Connecting")
                }
            }
            .font(.system(size: 11))
            .foregroundStyle(AppColor.secondaryText)
            .tint(AppColor.accent)
        } else if let errorMessage = viewModel.errorMessage {
            ScrollView {
                Text(errorMessage)
                    .font(.system(size: 12))
                    .foregroundStyle(AppColor.removedText)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else if let note = viewModel.note {
            Text(note)
                .font(.system(size: 11))
                .foregroundStyle(AppColor.tertiaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    var buttons: some View {
        HStack(spacing: 10) {
            Spacer()

            Button(viewModel.isWorking ? "Stop" : "Cancel", action: viewModel.cancel)
                .buttonStyle(PlainPillButtonStyle())
                .keyboardShortcut(.cancelAction)

            Button(viewModel.mode == .create ? "Create" : "Clone", action: viewModel.submit)
                .buttonStyle(PrimaryPillButtonStyle())
                .keyboardShortcut(.defaultAction)
                .disabled(!viewModel.canSubmit)
        }
    }

    func field(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(AppColor.tertiaryText)
            content()
        }
    }
}
