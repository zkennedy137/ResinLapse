import Foundation

/// Everything the screens show, kept in step with the computer by polling its web API.
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var server: Server?
    @Published private(set) var state: ServerState?
    @Published private(set) var images: [CapturedImage] = []
    @Published private(set) var videos: [VideoFile] = []
    @Published private(set) var connectionLost = false
    @Published var notice: String?

    private static let serverKey = "serverAddress"
    private var pollTask: Task<Void, Never>?

    init() {
        if let saved = UserDefaults.standard.string(forKey: AppModel.serverKey) {
            server = Server(address: saved)
        }
    }

    private var api: API? { server.map { API(server: $0) } }

    // MARK: Connecting

    /// Returns nil on success, or a message explaining what went wrong.
    func connect(address: String) async -> String? {
        guard let candidate = Server(address: address) else {
            return "That doesn't look like an address. Try something like 192.168.1.20:8080."
        }
        do {
            let first = try await API(server: candidate).state()
            UserDefaults.standard.set(candidate.baseURL.absoluteString, forKey: AppModel.serverKey)
            state = first
            connectionLost = false
            server = candidate
            return nil
        } catch {
            return "Could not reach ResinLapse at \(candidate.displayName). \(error.localizedDescription)"
        }
    }

    func disconnect() {
        stopPolling()
        UserDefaults.standard.removeObject(forKey: AppModel.serverKey)
        server = nil
        state = nil
        images = []
        videos = []
        connectionLost = false
    }

    // MARK: Polling

    func startPolling() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                guard let model = self else { return }
                await model.refreshState()
                if tick % 2 == 0 { await model.refreshImages() }
                if tick % 3 == 0 { await model.refreshVideos() }
                tick += 1
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    func refreshState(rescanCameras: Bool = false) async {
        guard let api else { return }
        do {
            let fresh = try await api.state(refreshCameras: rescanCameras)
            if fresh != state { state = fresh }
            if connectionLost { connectionLost = false }
        } catch {
            if !Task.isCancelled && !connectionLost { connectionLost = true }
        }
    }

    func refreshImages() async {
        guard let api, let fresh = try? await api.images() else { return }
        if fresh != images { images = fresh }
    }

    func refreshVideos() async {
        guard let api, let fresh = try? await api.videos() else { return }
        if fresh != videos { videos = fresh }
    }

    // MARK: Actions

    func selectCamera(_ id: String) async {
        await perform { api in try await api.selectCamera(id) }
    }

    func startOrStop() async {
        let capturing = state?.phase == "capturing"
        await perform { api in
            if capturing {
                return try await api.stop()
            } else {
                return try await api.start()
            }
        }
    }

    func download(_ video: VideoFile) async -> URL? {
        guard let api else { return nil }
        do {
            return try await api.download(video)
        } catch {
            notice = "Download failed. \(error.localizedDescription)"
            return nil
        }
    }

    private func perform(_ action: (API) async throws -> ActionResult) async {
        guard let api else { return }
        do {
            let result = try await action(api)
            if !result.ok && !result.message.isEmpty { notice = result.message }
        } catch {
            notice = error.localizedDescription
        }
        await refreshState()
    }
}
