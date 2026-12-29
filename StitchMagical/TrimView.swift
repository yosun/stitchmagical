import SwiftUI

struct TrimView: View {
    let image: UIImage
    let number: Int
    let save: (Piece) -> Void
    @State private var piece: Piece
    @Environment(\.dismiss) private var dismiss

    init(image: UIImage, piece: Piece, number: Int, save: @escaping (Piece) -> Void) {
        self.image = image
        self.number = number
        self.save = save
        _piece = State(initialValue: piece)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if piece.uncertain {
                    Text("No clear overlap. Check the top edge against the previous screenshot before confirming.")
                        .font(.footnote).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                Image(uiImage: image).resizable().scaledToFit()
                    .overlay { bounds }
                    .accessibilityHidden(true)
                    .shadow(color: .black.opacity(0.09), radius: 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                VStack(spacing: 10) {
                    edge("Top", value: $piece.top, limit: max(0, piece.bottom - 0.01))
                    edge("Bottom", value: Binding(
                        get: { 1 - piece.bottom }, set: { piece.bottom = 1 - $0 }
                    ), limit: max(0, 1 - piece.top - 0.01))
                    Button("Use full screenshot") {
                        piece.top = 0
                        piece.bottom = 1
                    }
                    .font(.subheadline.weight(.semibold))
                }
                .padding(16)
                .background(.regularMaterial, in: .rect(cornerRadius: 22))
            }
            .padding()
            .background(CanvasBackground())
            .navigationTitle("Trim screenshot \(number)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        piece.uncertain = false
                        save(piece)
                        dismiss()
                    }
                }
            }
        }
    }

    private var bounds: some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            let start = CGFloat(piece.top) * height
            let end = CGFloat(piece.bottom) * height
            ZStack(alignment: .top) {
                Color.black.opacity(0.6).frame(height: start)
                Color.black.opacity(0.6).frame(height: height - end).offset(y: end)
                Rectangle().strokeBorder(.purple, lineWidth: 2)
                    .frame(height: end - start).offset(y: start)
                handle(y: start, height: height, top: true)
                handle(y: end, height: height, top: false)
            }
            .coordinateSpace(name: "crop")
        }
    }

    private func handle(y: CGFloat, height: CGFloat, top: Bool) -> some View {
        Capsule().fill(.white)
            .frame(width: 38, height: 4)
            .padding(5)
            .background(.purple, in: .capsule)
            .frame(width: 80, height: 44)
            .contentShape(Rectangle())
            .offset(y: y - 22)
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("crop"))
                .onChanged { drag in
                    let value = Double(drag.location.y / max(1, height))
                    if top {
                        piece.top = max(0, min(piece.bottom - 0.01, value))
                    } else {
                        piece.bottom = min(1, max(piece.top + 0.01, value))
                    }
                })
    }

    private func edge(_ title: String, value: Binding<Double>, limit: Double) -> some View {
        HStack {
            Text(title).font(.subheadline).frame(minWidth: 58, alignment: .leading)
            Slider(value: Binding(
                get: { value.wrappedValue },
                set: { value.wrappedValue = min($0, limit) }
            ), in: 0...1)
            .accessibilityLabel("Trim from \(title)")
            Text(value.wrappedValue, format: .percent.precision(.fractionLength(1)))
                .monospacedDigit().font(.caption).frame(minWidth: 48, alignment: .trailing)
        }
    }
}
