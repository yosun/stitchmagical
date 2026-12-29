import SwiftUI
import UIKit

struct ReviewView: View {
    let draft: Draft
    let close: () -> Void
    @State private var pieces: [Piece]
    @State private var showJoins = true
    @State private var panel: Panel?
    @State private var confirmClose = false

    init(draft: Draft, close: @escaping () -> Void) {
        self.draft = draft
        self.close = close
        _pieces = State(initialValue: draft.analysis.pieces)
    }

    private enum Panel: Identifiable {
        case order, trim(Int), export

        var id: Int {
            switch self {
            case .order: -1
            case .export: -2
            case .trim(let position): position
            }
        }
    }

    private var warningCount: Int {
        pieces.filter(\.uncertain).count
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { confirmClose = true } label: {
                    Image(systemName: "xmark")
                        .frame(width: 44, height: 44)
                        .background(.regularMaterial, in: .circle)
                }
                .accessibilityLabel("Close stitch")
                .confirmationDialog("Close this stitch?", isPresented: $confirmClose,
                                    titleVisibility: .visible) {
                    Button("Close stitch", role: .destructive, action: close)
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Unsaved edits will be lost. Your originals and saved images will stay in Photos.")
                }
                Spacer()
                VStack(spacing: 3) {
                    Text("Your stitch")
                        .font(.system(.headline, design: .rounded).bold())
                    Text("\(pieces.count) screenshots")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button { showJoins.toggle() } label: {
                    Image(systemName: showJoins ? "eye.slash" : "eye")
                        .frame(width: 44, height: 44)
                        .background(.regularMaterial, in: .circle)
                }
                .accessibilityLabel(showJoins ? "Hide join markers" : "Show join markers")
            }
            .font(.headline)
            .buttonStyle(.plain)
            .padding(.horizontal, 18)
            .padding(.vertical, 8)

            ScrollViewReader { reader in
                if warningCount > 0 {
                    Button {
                        if let first = pieces.first(where: \.uncertain) {
                            showJoins = true
                            withAnimation { reader.scrollTo(first.index, anchor: .top) }
                        }
                    } label: {
                        Label(warningCount == 1 ? "Check 1 unmatched join" : "Check \(warningCount) unmatched joins",
                              systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline.bold())
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(.orange.opacity(0.18), in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .padding(.bottom, 6)
                }
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(pieces.enumerated()), id: \.element.index) { position, piece in
                            Button { panel = .trim(position) } label: {
                                SliceView(image: draft.images[piece.index], piece: piece)
                                    .contentShape(Rectangle())
                                    .overlay(alignment: .topTrailing) {
                                        if showJoins && position > 0 {
                                            JoinMarker(position: position, uncertain: piece.uncertain)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .id(piece.index)
                            .accessibilityLabel("Trim screenshot \(position + 1)" +
                                (piece.uncertain ? ", unmatched join" : ""))
                        }
                    }
                    .frame(maxWidth: 490)
                    .clipShape(.rect(cornerRadius: 18))
                    .shadow(color: .black.opacity(0.09), radius: 10, y: 3)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                }
            }

            VStack(spacing: 12) {
                Text("Tap a screenshot to trim · \(status)")
                    .font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                HStack(spacing: 14) {
                    Button { panel = .order } label: {
                        Label("Order", systemImage: "arrow.up.arrow.down")
                            .font(.headline)
                            .padding(.horizontal, 18)
                            .frame(minHeight: 56)
                            .background(Color.accentColor.opacity(0.12), in: .rect(cornerRadius: 19))
                    }
                    Button { panel = .export } label: {
                        Label("Export", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(ActionStyle())
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
            .frame(maxWidth: 540)
        }
        .modifier(ProtectChatSnapshot())
        .sheet(item: $panel) { sheet in
            Group {
                switch sheet {
                case .order:
                    OrderView(draft: draft, pieces: pieces) { pieces = $0 }
                case .trim(let position):
                    let piece = pieces[position]
                    TrimView(image: draft.images[piece.index], piece: piece, number: position + 1) {
                        pieces[position] = $0
                    }
                case .export:
                    ExportView(draft: draft, pieces: pieces)
                        .presentationDetents([.medium, .large])
                }
            }
            .modifier(ProtectChatSnapshot())
        }
    }

    private var status: String {
        pieces.map(\.index) == draft.analysis.pieces.map(\.index)
            ? draft.analysis.intelligence : "Custom order"
    }
}

private struct SliceView: View {
    let image: UIImage
    let piece: Piece

    var body: some View {
        let fraction = CGFloat(piece.bottom - piece.top)
        GeometryReader { geo in
            let height = geo.size.height / fraction
            Image(uiImage: image).resizable()
                .frame(width: geo.size.width, height: height)
                .offset(y: -height * CGFloat(piece.top))
        }
        .aspectRatio(image.size.width / (image.size.height * fraction), contentMode: .fit)
        .clipped()
    }
}

private struct JoinMarker: View {
    let position: Int
    let uncertain: Bool

    var body: some View {
        let tint = uncertain ? Color.orange : Color.accentColor
        VStack(alignment: .trailing, spacing: 3) {
            Rectangle().fill(tint).frame(height: 1)
            Label(uncertain ? "Check join" : "\(position + 1)",
                  systemImage: uncertain ? "exclamationmark.triangle.fill" : "scissors")
                .font(.caption2.bold())
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(.regularMaterial, in: .capsule)
                .overlay(Capsule().strokeBorder(tint, lineWidth: 1))
                .padding(.trailing, 5)
        }
        .foregroundStyle(.primary)
        .allowsHitTesting(false)
    }
}

private struct OrderView: View {
    let draft: Draft
    let pieces: [Piece]
    let apply: ([Piece]) -> Void
    @State private var order: [Int]
    @State private var busy = false
    @Environment(\.dismiss) private var dismiss

    init(draft: Draft, pieces: [Piece], apply: @escaping ([Piece]) -> Void) {
        self.draft = draft
        self.pieces = pieces
        self.apply = apply
        _order = State(initialValue: pieces.map(\.index))
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(order, id: \.self) { index in
                        HStack(spacing: 12) {
                            Image(uiImage: draft.images[index]).resizable().scaledToFill()
                                .frame(width: 44, height: 70).clipped()
                                .clipShape(.rect(cornerRadius: 6))
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Screenshot \(index + 1)").font(.headline)
                                Text(verbatim: draft.analysis.scans[index].lines.prefix(3).joined(separator: " "))
                                    .font(.caption).lineLimit(2).foregroundStyle(.secondary)
                            }
                        }
                        .deleteDisabled(order.count <= 2)
                    }
                    .onMove { order.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { offsets in
                        if order.count - offsets.count >= 2 { order.remove(atOffsets: offsets) }
                    }
                } header: {
                    Text("First to last")
                } footer: {
                    Text("Drag to reorder or remove extras. Changing the order recalculates all crops, including manual trims.")
                }
                Button("Use automatic order") { order = draft.analysis.pieces.map(\.index) }
                Button("Use selection order") { order = Array(draft.urls.indices) }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Order")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        guard order != pieces.map(\.index) else { dismiss(); return }
                        busy = true
                        Task {
                            let scans = draft.analysis.scans
                            let indices = order
                            let updated = await Task.detached(priority: .userInitiated) {
                                Matcher.plan(scans, order: indices)
                            }.value
                            apply(updated)
                            dismiss()
                        }
                    }
                }
            }
            .disabled(busy)
            .interactiveDismissDisabled(busy)
            .overlay { if busy { ProgressView() } }
        }
    }
}
