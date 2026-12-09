//
//  DiffLine.swift
//  GitCat
//
//  Created by Filip Čulig on 24.10.2026..
//

import Foundation

// MARK: - Diff -

struct Diff {
    let lines: [DiffLine]
    let isBinary: Bool
}

// MARK: - DiffLine -

/// One line of a unified diff.
struct DiffLine: Identifiable, Equatable {
    enum Kind {
        /// `@@ -14,9 +14,13 @@` line that starts a hunk.
        case hunk
        case context
        case added
        case removed
    }

    let id: Int
    let kind: Kind
    let text: String
    /// Line number in the old version, `nil` for added lines and hunk headers.
    let oldNumber: Int?
    /// Line number in the new version, `nil` for removed lines and hunk headers.
    let newNumber: Int?
}

extension DiffLine {
    /// Text puts tabs on its own stops, which don't line up with the monospaced columns the diff width is measured in.
    var displayText: String {
        text.replacingOccurrences(of: "\t", with: "    ")
    }
}
