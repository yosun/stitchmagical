import SwiftUI
import PhotosUI

@main
struct StitchMagicalApp: App {
    init() {
        Workspace.clearOldSessions()
    }

    var body: some Scene {
        WindowGroup {
            StudioView()
        }
    }
}

struct StudioView: View {
    @State private var studio = Studio()
    @State private var selection: [PhotosPickerItem] = []
    @State private var showSettings = false
    @AppStorage("allowIntelligence") private var allowIntelligence = true

    var body: some View {
        @Bindable var model = studio
        ZStack {
            CanvasBackground()
            if let draft = studio.draft {
                ReviewView(draft: draft) { studio.draft = nil }
            } else if let step = studio.step {
                WorkingView(step: step, cancel: studio.cancel)
            } else {
                StartView(selection: $selection, showSettings: $showSettings) { sample in
                    studio.start(.sample(sample), allowIntelligence: allowIntelligence)
                }
            }
        }
        .onChange(of: selection) { _, items in
            guard !items.isEmpty else { return }
            selection = []
            studio.start(.photos(items), allowIntelligence: allowIntelligence)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView(allowIntelligence: $allowIntelligence)
        }
        .alert("Couldn’t start this stitch", isPresented: $model.showError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(studio.errorText)
        }
    }
}

/// Apply inside each presented view so a sheet cannot bypass the cover.
struct ProtectChatSnapshot: ViewModifier {
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        content
            .accessibilityHidden(phase != .active)
            .overlay {
                if phase != .active {
                    ZStack {
                        Color(uiColor: .systemBackground).ignoresSafeArea()
                        Image("Emblem").resizable().frame(width: 72, height: 72)
                            .clipShape(.rect(cornerRadius: 17))
                    }
                }
            }
    }
}

struct CanvasBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        LinearGradient(colors: scheme == .dark
            ? [Color(red: 0.10, green: 0.09, blue: 0.16), .black]
            : [Color(red: 0.95, green: 0.93, blue: 1), .white],
            startPoint: .top, endPoint: .bottom)
        .ignoresSafeArea()
    }
}

struct ActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.headline, design: .rounded).weight(.bold))
            .frame(maxWidth: .infinity, minHeight: 56)
            .foregroundStyle(.white)
            .background(
                LinearGradient(colors: [Color(red: 0.49, green: 0.34, blue: 0.99),
                                        Color(red: 0.35, green: 0.20, blue: 0.84)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                in: .rect(cornerRadius: 19)
            )
            .shadow(color: Color.purple.opacity(0.18), radius: 10, y: 5)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

private struct StartView: View {
    @Binding var selection: [PhotosPickerItem]
    @Binding var showSettings: Bool
    var sample: (SampleChat) -> Void

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        Image("Emblem").resizable().frame(width: 36, height: 36)
                            .clipShape(.rect(cornerRadius: 10))
                            .accessibilityHidden(true)
                        Text("StitchMagical")
                            .font(.system(.title2, design: .rounded).bold())
                            .tracking(-0.6)
                        Spacer()
                        Button { showSettings = true } label: {
                            Image(systemName: "gearshape")
                                .font(.title3)
                                .foregroundStyle(.primary)
                                .frame(width: 44, height: 44)
                                .background(.regularMaterial, in: .circle)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Settings")
                    }
                    Spacer(minLength: 24)
                    Image("Chats").resizable().scaledToFit()
                        .frame(maxWidth: 370, maxHeight: min(310, max(158, proxy.size.height * 0.36)))
                        .accessibilityHidden(true)
                    VStack(spacing: 12) {
                        Text("One seamless chat")
                            .font(.system(.largeTitle, design: .rounded).weight(.bold))
                            .tracking(-1)
                            .minimumScaleFactor(0.88)
                        Text("Turn overlapping screenshots into a single, shareable conversation.")
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .lineSpacing(3)
                            .frame(maxWidth: 310)
                    }
                    .multilineTextAlignment(.center)
                    .padding(.top, 24)
                    Spacer(minLength: 34)
                    PhotosPicker(selection: $selection, maxSelectionCount: 30,
                                 selectionBehavior: .ordered, matching: .images,
                                 preferredItemEncoding: .current) {
                        Label("Choose screenshots", systemImage: "photo.on.rectangle.angled")
                    }
                    .buttonStyle(ActionStyle())
                    Menu {
                        Button("Quick chat · 3 screenshots") { sample(.short) }
                        Button("Long chat · 12 screenshots") { sample(.long) }
                    } label: {
                        Label("Try a sample", systemImage: "sparkles")
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                            .frame(minHeight: 48)
                    }
                    .padding(.top, 6)
                    Spacer(minLength: 18)
                    Label("Processed on this device", systemImage: "lock.fill")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: 430, minHeight: max(0, proxy.size.height - 30))
                .padding(.horizontal, 26)
                .padding(.vertical, 15)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

private struct WorkingView: View {
    let step: String
    let cancel: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Image("Chats").resizable().scaledToFit().frame(maxWidth: 220)
                .accessibilityHidden(true)
            Text(step).font(.system(.title3, design: .rounded).bold())
                .multilineTextAlignment(.center)
            ProgressView().controlSize(.large).tint(.accentColor)
            Button("Cancel", role: .cancel, action: cancel).buttonStyle(.bordered)
        }
        .padding()
    }
}

private struct SettingsView: View {
    @Binding var allowIntelligence: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(isOn: $allowIntelligence) {
                        Label("Use Apple Intelligence", systemImage: "sparkles")
                    }
                    if allowIntelligence {
                        Text(Pipeline.modelStatus)
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Smart sorting")
                } footer: {
                    Text("On supported devices with iOS 26 or later, Apple’s on-device model can use chat excerpts to suggest the order when overlaps are unclear. Visual matching and text recognition work without it.")
                }
                Section("For the best stitch") {
                    Label("Choose 2–30 screenshots of one conversation.", systemImage: "photo.stack")
                    Label("Leave a few messages in common between screenshots. Keep the keyboard closed.", systemImage: "rectangle.on.rectangle")
                    Label("Check the order and tap any screenshot to adjust its crop.", systemImage: "crop")
                }
                Section("Privacy") {
                    Text("StitchMagical processes images locally and never uploads chat text. Temporary files are removed when you close a stitch. Only images you save or share leave the app.")
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

#Preview("Welcome") {
    StudioView()
}
