//
//  ShellService.swift
//  GitCat
//
//  Created by Filip Čulig on 29.09.2023..
//

import Foundation
import OSLog

// MARK: - ShellResult -
struct ShellResult {
    let output: String
    let errorOutput: String
    let exitCode: Int32

    var succeeded: Bool { exitCode == 0 }
}

// MARK: - ShellCancellation -
final class ShellCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false

    var isCancelled: Bool { lock.withLock { cancelled } }

    func cancel() {
        lock.withLock {
            cancelled = true
            process?.terminate()
        }
    }

    /// The process must be running, since terminating one that wasn't launched raises an exception.
    fileprivate func attach(_ process: Process) {
        lock.withLock {
            self.process = process
            if cancelled { process.terminate() }
        }
    }
}

// MARK: - ShellService -
class ShellService {
    // TODO: Make global file for these user defaults keys
    private static let workspacePathUserDefaultsKey = "WorkspacePath"
    // Apps opened from Finder get a minimal PATH without e.g. Homebrew, so git hooks fail on tools like git-lfs that
    // work in the terminal.
    private static let environment: [String: String] = {
        var environment = ProcessInfo.processInfo.environment
        let fallback = [environment["PATH"], "/opt/homebrew/bin", "/usr/local/bin"].compactMap { $0 }.joined(separator: ":")
        environment["PATH"] = loginShellPath() ?? fallback
        return environment
    }()
}

// MARK: - Public methods -

extension ShellService {
    /// Executes the command in `directory`, or in the selected workspace when no directory is given, and returns its
    /// standard output. Use `run` when failures matter.
    @discardableResult func execute(_ command: String, in directory: String? = nil) -> String {
        run(command, in: directory).output
    }

    /// Executes the command in `directory`, or in the selected workspace when no directory is given.
    /// `onErrorOutput` gets standard error as it arrives, on a background thread.
    func run(_ command: String,
             in directory: String? = nil,
             cancellation: ShellCancellation? = nil,
             onErrorOutput: ((String) -> Void)? = nil) -> ShellResult {
        guard let workingDirectory = directory ?? UserDefaults.standard.string(forKey: Self.workspacePathUserDefaultsKey) else {
            Logger.shell.error("Can't run \(command): no workspace selected")
            return ShellResult(output: "", errorOutput: "No workspace selected", exitCode: -1)
        }

        let task = Process()
        let outputPipe = Pipe()
        let errorPipe = Pipe()

        task.standardOutput = outputPipe
        task.standardError = errorPipe
        task.standardInput = nil
        task.arguments = ["-c", command]
        task.executableURL = URL(fileURLWithPath: "/bin/zsh")
        task.environment = Self.environment
        task.currentDirectoryURL = URL(fileURLWithPath: workingDirectory)

        do {
            try task.run()
        } catch {
            Logger.shell.error("Couldn't launch \(command) in \(workingDirectory): \(error.localizedDescription)")
            return ShellResult(output: "", errorOutput: error.localizedDescription, exitCode: -1)
        }
        cancellation?.attach(task)

        // Both pipes are drained at the same time, otherwise a command that fills one of them blocks forever. Stderr is
        // read on a thread of its own: callers block Swift concurrency threads while they wait here, and once those
        // fill the user-initiated width, a block sent to the global queue never runs, so every caller waits forever.
        nonisolated(unsafe) var errorData = Data()
        let errorRead = DispatchSemaphore(value: 0)
        let errorReader = Thread {
            while case let data = errorPipe.fileHandleForReading.availableData, !data.isEmpty {
                errorData.append(data)
                onErrorOutput?(String(decoding: data, as: UTF8.self))
            }
            errorRead.signal()
        }
        errorReader.qualityOfService = .userInitiated
        errorReader.start()
        let outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
        errorRead.wait()
        task.waitUntilExit()

        let result = ShellResult(output: String(decoding: outputData, as: UTF8.self),
                                 errorOutput: String(decoding: errorData, as: UTF8.self),
                                 exitCode: task.terminationStatus)
        // Callers decide whether a non-zero exit is an error, e.g. comparing with a missing upstream is expected to fail.
        Logger.shell.debug("\(command) in \(workingDirectory) exited with \(result.exitCode)")
        return result
    }
}

// MARK: - Private methods -

private extension ShellService {
    /// The PATH the user's terminal has. Interactive, because some put it together in `.zshrc` rather than `.zprofile`.
    static func loginShellPath() -> String? {
        let marker = "__GITCAT_PATH__"
        let task = Process()
        let outputPipe = Pipe()
        task.executableURL = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh")
        // Markers separate the PATH from whatever the shell's startup files print.
        task.arguments = ["-i", "-l", "-c", "printf '\(marker)%s\(marker)' \"$PATH\""]
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = outputPipe
        task.standardError = FileHandle.nullDevice

        do {
            try task.run()
        } catch {
            Logger.shell.error("Couldn't launch the login shell: \(error.localizedDescription)")
            return nil
        }

        // A startup file that waits for something would otherwise block every git command.
        let timeout = DispatchWorkItem { task.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 5, execute: timeout)
        let output = String(decoding: outputPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        task.waitUntilExit()
        timeout.cancel()

        let parts = output.components(separatedBy: marker)
        guard parts.count >= 3, !parts[1].isEmpty else {
            Logger.shell.error("Couldn't read PATH from the login shell")
            return nil
        }
        return parts[1]
    }
}

// MARK: - Quoting -

extension String {
    /// Wrapped in single quotes, so the shell passes it on as a single argument without interpreting it.
    var shellQuoted: String {
        "'" + replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
