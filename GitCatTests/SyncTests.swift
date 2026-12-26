//
//  SyncTests.swift
//  GitCatTests
//
//  Created by Filip Čulig on 26.12.2026..
//

import Combine
import XCTest
@testable import GitCat

@MainActor
final class SyncTests: XCTestCase {
    private let shellService = ShellService()
    private lazy var gitService = GitService(shellService: shellService)
    private lazy var viewModel = WorkingCopyViewModel(gitService: gitService)
    private var root: URL!
    private var previousArguments: [String: Any] = [:]

    private var local: String { root.appendingPathComponent("local").path }
    private var other: String { root.appendingPathComponent("other").path }

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("GitCat \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        git("init --bare -b main remote.git", in: root.path)
        git("clone remote.git local", in: root.path)
        git("clone remote.git other", in: root.path)

        // The argument domain wins over the saved workspace without overwriting it.
        previousArguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        UserDefaults.standard.setVolatileDomain(previousArguments.merging(["WorkspacePath": local]) { $1 },
                                                forName: UserDefaults.argumentDomain)
    }

    override func tearDown() async throws {
        UserDefaults.standard.setVolatileDomain(previousArguments, forName: UserDefaults.argumentDomain)
        try FileManager.default.removeItem(at: root)
    }

    func testNothingIsAvailableWithoutRemote() async {
        commit("one", in: local)
        git("remote remove origin", in: local)
        await refresh()

        let reason = "This repository has no remote. Add a remote first."
        XCTAssertEqual(viewModel.fetchUnavailableReason, reason)
        XCTAssertEqual(viewModel.pullUnavailableReason, reason)
        XCTAssertEqual(viewModel.pushUnavailableReason, reason)
    }

    func testPushIsOnlyAvailableWithCommitsToPush() async {
        await refresh()
        XCTAssertEqual(viewModel.pushUnavailableReason, "There are no commits to push.")

        commit("one", in: local)
        await refresh()
        XCTAssertNil(viewModel.pushUnavailableReason, "An unpublished branch can be published")

        git("push -u origin main", in: local)
        await refresh()
        XCTAssertEqual(viewModel.pushUnavailableReason, "There are no new commits to push to origin/main.")
        XCTAssertNil(viewModel.fetchUnavailableReason)

        commit("two", in: local)
        await refresh()
        XCTAssertNil(viewModel.pushUnavailableReason)
        XCTAssertNotNil(viewModel.pullUnavailableReason)
    }

    func testPullIsAvailableOnceCommitsAreFetched() async {
        commit("one", in: other)
        git("push -u origin main", in: other)
        await refresh()
        XCTAssertNotNil(viewModel.pullUnavailableReason)

        // Also covers a clone of an empty repository, which has no HEAD to compare yet.
        git("fetch", in: local)
        await refresh()
        XCTAssertEqual(viewModel.upstream?.behind, 1)
        XCTAssertNil(viewModel.pullUnavailableReason)

        git("pull --ff-only", in: local)
        await refresh()
        XCTAssertNotNil(viewModel.pullUnavailableReason)
    }

    func testDivergedBranchCanNeitherPullNorPush() async {
        diverge()
        git("fetch", in: local)
        await refresh()

        let reason = "main and origin/main have different commits. Merge or rebase in a terminal first."
        XCTAssertEqual(viewModel.pullUnavailableReason, reason)
        XCTAssertEqual(viewModel.pushUnavailableReason, reason)
    }

    func testDetachedHeadCanOnlyFetch() async {
        commit("one", in: local)
        git("push -u origin main", in: local)
        git("checkout --detach", in: local)
        await refresh()

        XCTAssertNil(viewModel.fetchUnavailableReason)
        XCTAssertEqual(viewModel.pullUnavailableReason, "No branch is checked out. Check out a branch to pull.")
        XCTAssertEqual(viewModel.pushUnavailableReason, "No branch is checked out. Check out a branch to push.")
    }

    func testRejectedPushIsExplained() async {
        diverge()
        await refresh()
        XCTAssertNil(viewModel.pushUnavailableReason)

        let error = await syncError(after: viewModel.push)
        XCTAssertEqual(error?.title, "Could not push to origin")
        XCTAssertEqual(error?.message.hasPrefix("The remote branch has commits that you do not have."), true)
        XCTAssertNil(viewModel.operation)
    }

    func testFetchFromMissingRepositoryIsExplained() async {
        git("remote set-url origin /missing/repository.git", in: local)
        await refresh()

        let error = await syncError(after: viewModel.fetch)
        XCTAssertEqual(error?.title, "Could not fetch from origin")
        XCTAssertEqual(error?.message.hasPrefix("Git did not find the remote repository."), true)
    }

    func testUnknownErrorKeepsMessageFromGit() {
        XCTAssertEqual(GitError(message: "fatal: something else").syncMessage, "fatal: something else")
    }
}

// MARK: - Helpers -

private extension SyncTests {
    func git(_ arguments: String, in directory: String) {
        let result = shellService.run("git -c user.name=Test -c user.email=test@example.com -c commit.gpgsign=false \(arguments)",
                                      in: directory)
        XCTAssertTrue(result.succeeded, result.errorOutput)
    }

    func commit(_ message: String, in directory: String) {
        git("commit --allow-empty -m \(message)", in: directory)
    }

    func diverge() {
        commit("one", in: local)
        git("push -u origin main", in: local)
        git("pull", in: other)
        commit("theirs", in: other)
        git("push", in: other)
        commit("ours", in: local)
    }

    func refresh() async {
        _ = viewModel
        await gitService.refresh()
        // The published values arrive with the next pass of the main queue.
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
    }

    func syncError(after action: () -> Void) async -> SyncError? {
        let failed = expectation(description: "Error is shown")
        let cancellable = viewModel.$syncError.compactMap { $0 }.sink { _ in failed.fulfill() }
        defer { cancellable.cancel() }
        action()
        await fulfillment(of: [failed], timeout: 10)
        return viewModel.syncError
    }
}
