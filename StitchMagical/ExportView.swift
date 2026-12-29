import CoreTransferable
import SwiftUI
import Photos
import ImageIO
import UniformTypeIdentifiers

private struct ExportImage: Transferable {
    let url: URL
    // Keep the session's files available while the share sheet transfers the PNG.
    let workspace: Workspace

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .png) { image in
            SentTransferredFile(image.url)
        }
    }
}

struct ExportView: View {
    let draft: Draft
    let pieces: [Piece]
    @State private var exported: ExportImage?
    @State private var exportID = UUID()
    @State private var dimensions = ""
    @State private var saving = false
    @State private var saved = false
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    private var file: URL {
        draft.files.directory
            .appendingPathComponent(exportID.uuidString, isDirectory: true)
            .appendingPathComponent("StitchMagical.png")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    if let exported {
                        Image(systemName: saved ? "checkmark.circle.fill" : "photo.on.rectangle")
                            .font(.system(size: 42, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                            .accessibilityHidden(true)
                        Text(saved ? "Saved to Photos" : "Ready to share")
                            .font(.system(.title, design: .rounded).bold())
                        Text("PNG  ·  \(dimensions) pixels")
                            .foregroundStyle(.secondary).font(.subheadline)
                        if pieces.contains(where: \.uncertain) {
                            Label("Some joins are unmatched. Check for repeated messages before sharing.",
                                  systemImage: "exclamationmark.triangle")
                                .font(.footnote)
                        }
                        Button(action: save) {
                            Label(saved ? "Saved" : "Save to Photos",
                                  systemImage: saved ? "checkmark" : "square.and.arrow.down")
                        }
                        .buttonStyle(ActionStyle())
                        .disabled(saving || saved)
                        .opacity(saving || saved ? 0.6 : 1)
                        ShareLink(item: exported, preview: SharePreview("StitchMagical.png")) {
                            Label("Share PNG", systemImage: "square.and.arrow.up")
                                .font(.headline).frame(minHeight: 44)
                        }
                    } else if problem == nil {
                        ProgressView("Creating PNG…").padding(.top, 72)
                    }
                    if let problem {
                        Text(problem).font(.subheadline).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: 420)
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .background(CanvasBackground())
            .navigationTitle("Export")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(exported != nil ? "Done" : "Close") { dismiss() }.disabled(saving)
                }
            }
            .interactiveDismissDisabled(saving)
            .task {
                guard exported == nil else { return }
                do {
                    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                            withIntermediateDirectories: true)
                    try await draft.pipeline.render(draft.urls, pieces: pieces, to: file)
                    try Task.checkCancellation()
                    guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
                          let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                          let width = info[kCGImagePropertyPixelWidth] as? Int,
                          let height = info[kCGImagePropertyPixelHeight] as? Int else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    dimensions = "\(width) × \(height)"
                    exported = ExportImage(url: file, workspace: draft.files)
                } catch {
                    problem = error.localizedDescription
                }
            }
        }
    }

    private func save() {
        saving = true
        problem = nil
        let url = file
        Task {
            defer { saving = false }
            let access = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard access == .authorized || access == .limited else {
                problem = "Allow photo additions in Settings, or use Share PNG to save to Files."
                return
            }
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    let request = PHAssetCreationRequest.forAsset()
                    request.addResource(with: .photo, fileURL: url, options: nil)
                }
                saved = true
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}
