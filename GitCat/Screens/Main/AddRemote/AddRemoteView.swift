//
//  AddRemoteView.swift
//  GitCat
//
//  Created by Filip Čulig on 26.12.2026..
//

import SwiftUI

// MARK: - AddRemoteView -
struct AddRemoteView: View {
    @ObservedObject private var viewModel: AddRemoteViewModel
    @FocusState private var isURLFocused: Bool

    // MARK: - Initializer -

    init(viewModel: AddRemoteViewModel) {
        self.viewModel = viewModel
    }

    // MARK: - Body -

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Add Remote")
                .font(.system(size: 17, weight: .semibold))

            form
                .disabled(viewModel.isWorking)

            // Constant height, so the buttons stay in place when an error appears.
            ScrollView {
                if let errorMessage = viewModel.errorMessage {
                    Text(errorMessage)
                        .font(.system(size: 12))
                        .foregroundStyle(AppColor.removedText)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(height: 32)

            buttons
        }
        .font(.system(size: 13))
        .foregroundStyle(AppColor.primaryText)
        .padding(24)
        .frame(width: 460)
        .background(AppColor.background)
        .interactiveDismissDisabled(viewModel.isWorking)
        .onAppear { isURLFocused = true }
    }
}

// MARK: - Sections -

private extension AddRemoteView {
    var form: some View {
        VStack(alignment: .leading, spacing: 14) {
            field("Repository URL") {
                // A plain string literal is read as Markdown, which turns the URL into a blue link.
                TextField("Repository URL",
                          text: $viewModel.url,
                          prompt: Text(verbatim: "https://github.com/owner/repository.git"))
                    .focused($isURLFocused)
            }

            field("Name") {
                TextField("origin", text: $viewModel.name)
            }
        }
        .textFieldStyle(.roundedBorder)
        .autocorrectionDisabled()
    }

    var buttons: some View {
        HStack(spacing: 10) {
            Spacer()

            Button("Cancel", action: viewModel.cancel)
                .buttonStyle(PlainPillButtonStyle())
                .keyboardShortcut(.cancelAction)
                .disabled(viewModel.isWorking)

            Button("Add") { Task { await viewModel.submit() } }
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
