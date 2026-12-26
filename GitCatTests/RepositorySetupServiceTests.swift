//
//  RepositorySetupServiceTests.swift
//  GitCatTests
//
//  Created by Filip Čulig on 26.12.2026..
//

import XCTest
@testable import GitCat

@MainActor
final class RepositorySetupServiceTests: XCTestCase {
    private let shellService = ShellService()
    private lazy var service = RepositorySetupService(shellService: shellService, fileService: FileService())
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("GitCat it's \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try FileManager.default.removeItem(at: directory)
    }

    func testRepositoryName() {
        let names = ["https://github.com/owner/repo.git": "repo",
                     "https://github.com/owner/repo/": "repo",
                     "git@github.com:owner/repo.git": "repo",
                     "host:repo": "repo",
                     " ssh://git@host:22/owner/my.repo ": "my.repo",
                     "": ""]
        for (remote, name) in names {
            XCTAssertEqual(RepositorySetupService.repositoryName(from: remote), name)
        }
    }

    func testNameFollowsRemoteUntilEdited() {
        let viewModel = RepositorySetupViewModel(mode: .clone, location: directory, service: service)

        viewModel.remote = "https://github.com/owner/first.git"
        XCTAssertEqual(viewModel.name, "first")
        viewModel.editName("first")
        viewModel.remote = "https://github.com/owner/second.git"
        XCTAssertEqual(viewModel.name, "second")

        viewModel.editName("mine")
        viewModel.remote = "https://github.com/owner/third.git"
        XCTAssertEqual(viewModel.name, "mine")
        XCTAssertTrue(viewModel.canSubmit)

        viewModel.editName("a/b")
        XCTAssertFalse(viewModel.canSubmit)
    }

    func testParseProgress() {
        XCTAssertEqual(RepositorySetupService.parseProgress("Receiving objects:  44% (4/9)\rReceiving objects:  45% (5/9)\r"),
                       CloneProgress(phase: "Receiving objects", percentage: 45))
        XCTAssertEqual(RepositorySetupService.parseProgress("remote: Counting objects: 100% (9/9), done.\n"),
                       CloneProgress(phase: "Counting objects", percentage: 100))
        XCTAssertNil(RepositorySetupService.parseProgress("Cloning into 'repo'...\n"))
    }

    func testCreateKeepsExistingFilesAndRejectsRepository() async throws {
        let destination = directory.appendingPathComponent("new")
        let file = destination.appendingPathComponent("file.txt")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        try "content".write(to: file, atomically: true, encoding: .utf8)

        try await service.create(at: destination)

        XCTAssertTrue(FileService().isGitRepository(at: destination.path))
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "content")
        await assertGitError { try await self.service.create(at: destination) }
    }

    func testClone() async throws {
        let source = try await makeSource()
        let destination = directory.appendingPathComponent("clone")

        try await service.clone(from: source.path, to: destination) { _ in }

        XCTAssertTrue(FileManager.default.fileExists(atPath: destination.appendingPathComponent("file.txt").path))
        await assertGitError { try await self.service.clone(from: source.path, to: destination) { _ in } }
    }

    func testFailedCloneReportsGitMessage() async {
        let destination = directory.appendingPathComponent("clone")
        do {
            try await service.clone(from: directory.appendingPathComponent("missing").path, to: destination) { _ in }
            XCTFail("Clone should fail")
        } catch {
            XCTAssertTrue(error.localizedDescription.hasPrefix("fatal:"), error.localizedDescription)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
    }

    func testCancelledCloneRemovesDestination() async throws {
        let destination = directory.appendingPathComponent("clone")
        let (listener, port) = try makeSilentListener()
        defer { close(listener) }

        let start = Date.now
        let task = Task { try await self.service.clone(from: "ssh://127.0.0.1:\(port)/repo", to: destination) { _ in } }
        try await Task.sleep(for: .seconds(1))
        task.cancel()

        do {
            try await task.value
            XCTFail("Clone should be cancelled")
        } catch {
            XCTAssertTrue(error is CancellationError, "\(error)")
        }
        XCTAssertLessThan(Date.now.timeIntervalSince(start), 10)
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
    }
}

private extension RepositorySetupServiceTests {
    func makeSource() async throws -> URL {
        let source = directory.appendingPathComponent("source")
        try await service.create(at: source)
        let result = shellService.run("echo a > file.txt && git add . && git -c user.name=T -c user.email=t@example.com "
                                      + "-c commit.gpgsign=false commit -qm first", in: source.path)
        XCTAssertTrue(result.succeeded, result.errorOutput)
        return source
    }

    /// Accepts connections but never answers, so ssh waits for it.
    func makeSilentListener() throws -> (Int32, UInt16) {
        let listener = socket(AF_INET, SOCK_STREAM, 0)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let result = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(listener, $0, length) | listen(listener, 1) | getsockname(listener, $0, &length)
            }
        }
        try XCTSkipIf(result != 0, "Couldn't listen on a local port")
        return (listener, UInt16(bigEndian: address.sin_port))
    }

    func assertGitError(_ body: () async throws -> Void) async {
        do {
            try await body()
            XCTFail("Expected a GitError")
        } catch {
            XCTAssertTrue(error is GitError, "\(error)")
        }
    }
}
