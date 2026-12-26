//
//  AddRemoteTests.swift
//  GitCatTests
//
//  Created by Filip Čulig on 26.12.2026..
//

import XCTest
@testable import GitCat

@MainActor
final class AddRemoteTests: XCTestCase {
    private let shellService = ShellService()
    private lazy var gitService = GitService(shellService: shellService)
    private var directory: URL!
    private var previousArguments: [String: Any] = [:]

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("GitCat it's \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        XCTAssertTrue(shellService.run("git init", in: directory.path).succeeded)

        // The argument domain wins over the saved workspace without overwriting it.
        previousArguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        UserDefaults.standard.setVolatileDomain(previousArguments.merging(["WorkspacePath": directory.path]) { $1 },
                                                forName: UserDefaults.argumentDomain)
    }

    override func tearDown() async throws {
        UserDefaults.standard.setVolatileDomain(previousArguments, forName: UserDefaults.argumentDomain)
        try FileManager.default.removeItem(at: directory)
    }

    func testAddsRemoteAndPublishesIt() async {
        let published = expectation(description: "Remote is published")
        let cancellable = gitService.remotes.sink { if $0 == ["origin"] { published.fulfill() } }
        defer { cancellable.cancel() }
        let viewModel = AddRemoteViewModel(gitService: gitService)
        var isClosed = false
        viewModel.onClose = { isClosed = true }

        XCTAssertFalse(viewModel.canSubmit)
        viewModel.url = " https://example.com/it's.git\n"
        await viewModel.submit()
        await fulfillment(of: [published], timeout: 5)

        XCTAssertTrue(isClosed)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertEqual(shellService.execute("git remote get-url origin", in: directory.path),
                       "https://example.com/it's.git\n")
    }

    func testFailureKeepsFormOpen() async {
        let viewModel = AddRemoteViewModel(gitService: gitService)
        viewModel.onClose = { XCTFail("The form should stay open") }
        viewModel.name = "not valid"
        viewModel.url = "https://example.com/repository.git"

        await viewModel.submit()

        XCTAssertNotNil(viewModel.errorMessage)
        XCTAssertFalse(viewModel.isWorking)
        XCTAssertEqual(shellService.execute("git remote", in: directory.path), "")
    }

    func testCommitOnlyPushesWithRemote() async throws {
        let viewModel = WorkingCopyViewModel(gitService: gitService)
        viewModel.pushesAfterCommit = true
        XCTAssertFalse(viewModel.hasRemote)
        XCTAssertEqual(viewModel.commitTitle, "Commit")

        let updated = expectation(description: "Remotes are updated")
        let cancellable = viewModel.$remotes.sink { if $0 == ["origin"] { updated.fulfill() } }
        defer { cancellable.cancel() }
        try await gitService.addRemote(name: "origin", url: "https://example.com/repository.git")
        await fulfillment(of: [updated], timeout: 5)

        XCTAssertTrue(viewModel.hasRemote)
        XCTAssertEqual(viewModel.commitTitle, "Commit & Push")
    }
}
