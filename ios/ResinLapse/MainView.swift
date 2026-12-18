import SwiftUI
import UIKit

/// Live feed, camera menu, start/stop and the list of finished videos.
/// The images sidebar opens from the button at the top right.
struct MainView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var stream = MJPEGStream()
    @State private var showImages = false
    @State private var showServer = false
    @State private var downloading: String?
    @State private var shared: SharedFile?

    private var phase: String { model.state?.phase ?? "idle" }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    statusRow
                    cameraRow
                    feed
                    startStopButton
                    videosSection
                }
                .padding()
            }
            .navigationTitle("ResinLapse")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showServer = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Server")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showImages.toggle() } label: { Image(systemName: "sidebar.right") }
                        .accessibilityLabel(showImages ? "Close images sidebar" : "Open images sidebar")
                }
            }
            .inspector(isPresented: $showImages) {
                ImagesPanel()
                    .inspectorColumnWidth(min: 260, ideal: 320, max: 420)
                    .presentationDetents([.medium, .large])
            }
        }
        .sheet(isPresented: $showServer) { serverSheet }
        .sheet(item: $shared) { file in ShareSheet(url: file.url) }
        .alert("ResinLapse", isPresented: noticeShown) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.notice ?? "")
        }
        .onAppear(perform: activate)
        .onDisappear(perform: deactivate)
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active { activate() } else { deactivate() }
        }
    }

    // MARK: Sections

    private var statusRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle()
                .fill(statusColor)
                .frame(width: 9, height: 9)
            Text(statusText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var statusColor: Color {
        if model.connectionLost { return .gray }
        switch phase {
        case "capturing": return .red
        case "idle": return .gray
        default: return .yellow
        }
    }

    private var statusText: String {
        if model.connectionLost { return "Can't reach the computer. Retrying…" }
        return model.state?.message ?? "Connecting…"
    }

    private var cameraRow: some View {
        HStack {
            Text("Camera")
            Spacer()
            let cameras = model.state?.cameras ?? []
            if cameras.isEmpty {
                Text("No cameras found").foregroundStyle(.secondary)
            } else {
                Picker("Camera", selection: cameraSelection) {
                    ForEach(cameras) { camera in
                        Text(camera.name).tag(camera.id)
                    }
                }
                .pickerStyle(.menu)
            }
            Button {
                Task { await model.refreshState(rescanCameras: true) }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .accessibilityLabel("Look for cameras again")
        }
    }

    private var cameraSelection: Binding<String> {
        Binding(
            get: { model.state?.cameraID ?? "" },
            set: { id in Task { await model.selectCamera(id) } }
        )
    }

    private var feed: some View {
        ZStack {
            Color.black
            if let frame = stream.image {
                Image(uiImage: frame)
                    .resizable()
                    .scaledToFit()
            } else {
                ProgressView().tint(.white)
            }
            if let problem = model.state?.cameraError, !problem.isEmpty {
                Text(problem)
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white)
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black.opacity(0.65))
            }
        }
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityLabel("Live camera feed")
    }

    private var startStopButton: some View {
        Button {
            Task { await model.startOrStop() }
        } label: {
            Text(buttonTitle)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .tint(phase == "capturing" ? .red : .accentColor)
        .disabled(model.state == nil || model.connectionLost || phase == "encoding" || phase == "verifying")
    }

    private var buttonTitle: String {
        switch phase {
        case "capturing": return "Stop and build video"
        case "idle": return "Start time lapse"
        default: return "Building video…"
        }
    }

    private var videosSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Time-lapse videos")
                .font(.headline)
                .padding(.top, 8)
            if model.videos.isEmpty {
                Text("No videos yet. Finished time lapses are listed here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(model.videos) { video in
                    videoRow(video)
                    Divider()
                }
            }
        }
    }

    private func videoRow(_ video: VideoFile) -> some View {
        Button {
            save(video)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(video.name)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    Text("\(video.date.formatted(date: .abbreviated, time: .shortened)) · \(ByteCountFormatter.string(fromByteCount: Int64(video.size), countStyle: .file))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if downloading == video.name {
                    ProgressView()
                } else {
                    Image(systemName: "square.and.arrow.down")
                }
            }
            .contentShape(Rectangle())
        }
        .disabled(downloading != nil)
        .accessibilityHint("Downloads the video so you can save or share it")
    }

    private var serverSheet: some View {
        NavigationStack {
            Form {
                Section("Connected to") {
                    Text(model.server?.displayName ?? "")
                }
                Section {
                    Button("Disconnect", role: .destructive) {
                        showServer = false
                        model.disconnect()
                    }
                } footer: {
                    Text("Disconnecting only forgets the address on this iPhone. A recording in progress keeps running on the computer.")
                }
            }
            .navigationTitle("Server")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showServer = false }
                }
            }
        }
        .presentationDetents([.medium])
    }

    // MARK: Behaviour

    private var noticeShown: Binding<Bool> {
        Binding(get: { model.notice != nil }, set: { shown in if !shown { model.notice = nil } })
    }

    private func activate() {
        guard let server = model.server else { return }
        model.startPolling()
        stream.start(url: server.streamURL)
    }

    private func deactivate() {
        model.stopPolling()
        stream.stop()
    }

    private func save(_ video: VideoFile) {
        downloading = video.name
        Task {
            if let url = await model.download(video) {
                shared = SharedFile(url: url)
            }
            downloading = nil
        }
    }
}

struct SharedFile: Identifiable {
    let url: URL
    var id: URL { url }
}

/// The standard iOS share sheet (Save to Files, AirDrop, open in another app…).
struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
