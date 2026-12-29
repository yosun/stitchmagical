import Foundation
import Observation
import UIKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// A session owns only its own private temporary files. A cancelled task keeps
/// this object alive until outstanding reads and writes have finished.
final class Workspace: Sendable {
    private static let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("StitchMagical", isDirectory: true)
    let directory: URL

    init() throws {
        directory = Self.root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete]
        )
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    static func clearOldSessions() {
        // Called once per process at startup, before any scenes are created.
        try? FileManager.default.removeItem(at: root)
    }

    func store(_ item: PhotosPickerItem, index: Int) async throws -> URL {
        try Task.checkCancellation()
        guard let data = try await item.loadTransferable(type: Data.self) else {
            throw ImportError.unavailable(index + 1)
        }
        try Task.checkCancellation()
        let ext = item.supportedContentTypes.first?.preferredFilenameExtension ?? "img"
        let url = directory.appendingPathComponent("input-\(index)").appendingPathExtension(ext)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }
}

private enum ImportError: LocalizedError {
    case unavailable(Int)
    var errorDescription: String? {
        switch self {
        case .unavailable(let number):
            return "Couldn’t open screenshot \(number). Check that it’s available in Photos and try again."
        }
    }
}

struct Draft {
    let files: Workspace
    let pipeline: Pipeline
    let urls: [URL]
    let analysis: Analysis
    let images: [UIImage]
}

@MainActor @Observable
final class Studio {
    var draft: Draft?
    var step: String?
    var errorText = ""
    var showError = false
    private var job: Task<Void, Never>?

    func cancel() {
        job?.cancel()
        job = nil
        step = nil
    }

    enum Input {
        case photos([PhotosPickerItem])
        case sample(SampleChat)
    }

    func start(_ input: Input, allowIntelligence: Bool) {
        if case .photos(let items) = input, items.count < 2 {
            errorText = "Choose at least two screenshots from the same chat."
            showError = true
            return
        }
        cancel()
        step = "Preparing screenshots…"
        job = Task {
            do {
                let files = try Workspace()
                let pipeline = Pipeline()
                var urls: [URL] = []
                switch input {
                case .sample(let sample):
                    urls = try await sample.write(to: files.directory)
                case .photos(let items):
                    for (index, item) in items.enumerated() {
                        try Task.checkCancellation()
                        step = "Importing \(index + 1) of \(items.count)…"
                        urls.append(try await files.store(item, index: index))
                    }
                }
                try Task.checkCancellation()
                let count = urls.count
                step = "Reading 1 of \(count)…"
                let result = try await pipeline.analyze(urls, useAI: allowIntelligence) { done in
                    await self.readingProgress(done, total: count)
                }
                try Task.checkCancellation()
                step = "Building your stitch…"
                var images: [UIImage] = []
                for url in urls {
                    images.append(try await pipeline.thumbnail(url, maxSize: count > 12 ? 900 : 1440))
                }
                try Task.checkCancellation()
                draft = Draft(files: files, pipeline: pipeline, urls: urls, analysis: result, images: images)
            } catch {
                guard !Task.isCancelled else { return }
                errorText = error.localizedDescription
                showError = true
            }
            step = nil
            job = nil
        }
    }

    private func readingProgress(_ done: Int, total: Int) {
        guard !Task.isCancelled else { return }
        step = done == total ? "Finding the order…" : "Reading \(done + 1) of \(total)…"
    }
}
