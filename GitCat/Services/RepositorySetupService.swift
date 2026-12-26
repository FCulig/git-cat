//
//  RepositorySetupService.swift
//  GitCat
//
//  Created by Filip Čulig on 26.12.2026..
//

import Foundation
import OSLog

// MARK: - CloneProgress -
struct CloneProgress: Equatable {
    let phase: String
    let percentage: Int
}

// MARK: - RepositorySetupService -
final class RepositorySetupService {
    private let shellService: ShellService
    private let fileService: FileService

    // MARK: - Initializer -

    init(shellService: ShellService, fileService: FileService) {
        self.shellService = shellService
        self.fileService = fileService
    }
}

// MARK: - Public methods -

extension RepositorySetupService {
    @MainActor func create(at destination: URL) async throws {
        try await Task.detached(priority: .userInitiated) { [self] in
            // Git accepts a second init and reports success.
            if FileManager.default.fileExists(atPath: destination.path),
               fileService.isGitRepository(at: destination.path) {
                throw GitError(message: "\(destination.lastPathComponent) is already a Git repository.")
            }
            let result = shellService.run("\(GitCommands.initialize.rawValue) \(destination.path.shellQuoted)",
                                          in: destination.deletingLastPathComponent().path)
            guard result.succeeded else { throw failure(from: result) }
        }.value
    }

    /// Throws `CancellationError` when the surrounding task is cancelled. `onProgress` is called on a background thread.
    @MainActor func clone(from remote: String,
                          to destination: URL,
                          onProgress: @escaping @Sendable (CloneProgress) -> Void) async throws {
        let cancellation = ShellCancellation()
        try await withTaskCancellationHandler {
            try await Task.detached(priority: .userInitiated) { [self] in
                let destinationExisted = FileManager.default.fileExists(atPath: destination.path)
                if destinationExisted, !isEmptyDirectory(destination) {
                    throw GitError(message: "\(destination.lastPathComponent) already exists and is not empty.")
                }

                let command = "\(GitCommands.clone.rawValue) \(remote.shellQuoted) \(destination.path.shellQuoted)"
                let result = shellService.run(command,
                                              in: destination.deletingLastPathComponent().path,
                                              cancellation: cancellation) { output in
                    if let progress = Self.parseProgress(output) { onProgress(progress) }
                }

                if result.succeeded { return }
                if cancellation.isCancelled {
                    // Git cleans up after itself, except when it is stopped during the checkout.
                    if !destinationExisted { try? FileManager.default.removeItem(at: destination) }
                    throw CancellationError()
                }
                throw failure(from: result)
            }.value
        } onCancel: {
            cancellation.cancel()
        }
    }

    func isEmptyDirectory(_ url: URL) -> Bool {
        (try? FileManager.default.contentsOfDirectory(atPath: url.path).isEmpty) ?? false
    }

    static func repositoryName(from remote: String) -> String {
        var remote = remote.trimmingCharacters(in: .whitespacesAndNewlines)
        while remote.hasSuffix("/") { remote.removeLast() }
        if remote.hasSuffix(".git") { remote.removeLast(4) }
        while remote.hasSuffix("/") { remote.removeLast() }
        return remote.split(whereSeparator: { "/:".contains($0) }).last.map(String.init) ?? ""
    }

    /// Git separates progress updates with carriage returns: "Receiving objects:  45% (9/20)\r".
    static func parseProgress(_ output: String) -> CloneProgress? {
        output.split(whereSeparator: \.isNewline).reversed().lazy.compactMap { line in
            guard let match = line.firstMatch(of: /^(?:remote: )?([^:]+):\s+(\d+)% \(/),
                  let percentage = Int(match.2) else { return nil }
            return CloneProgress(phase: String(match.1), percentage: percentage)
        }.first
    }
}

// MARK: - Private methods -

private extension RepositorySetupService {
    func failure(from result: ShellResult) -> GitError {
        let message = result.errorOutput
            .split(whereSeparator: \.isNewline)
            .filter { !$0.hasPrefix("Cloning into") && !$0.hasPrefix("remote: Enumerating") && !$0.contains("% (") }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        Logger.git.error("Repository setup failed: \(message)")
        return GitError(message: message.isEmpty ? "Git failed with exit code \(result.exitCode)." : message)
    }
}
