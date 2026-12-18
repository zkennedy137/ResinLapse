import Foundation

// MARK: - Data returned by the ResinLapse web API

struct Camera: Codable, Identifiable, Hashable {
    let id: String
    let name: String
}

struct ServerState: Codable, Equatable {
    let phase: String  // idle | capturing | encoding | verifying
    let message: String
    let count: Int
    let cameraID: String
    let cameraError: String
    let cameras: [Camera]

    enum CodingKeys: String, CodingKey {
        case phase, message, count, cameras
        case cameraID = "camera_id"
        case cameraError = "camera_error"
    }
}

struct CapturedImage: Codable, Identifiable, Hashable {
    let session: String
    let name: String
    let mtime: Double
    let size: Int

    var id: String { session + "/" + name }
    var date: Date { Date(timeIntervalSince1970: mtime) }
}

struct VideoFile: Codable, Identifiable, Hashable {
    let name: String
    let mtime: Double
    let size: Int

    var id: String { name }
    var date: Date { Date(timeIntervalSince1970: mtime) }
}

struct ActionResult: Codable {
    let ok: Bool
    let message: String
}

// MARK: - Server address

struct Server: Equatable {
    static let defaultPort = 8080
    let baseURL: URL

    /// Accepts "192.168.1.20", "192.168.1.20:8080", "my-mac.local" or a full http:// URL.
    init?(address: String) {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let withScheme = text.contains("://") ? text : "http://" + text
        guard var parts = URLComponents(string: withScheme),
              let scheme = parts.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = parts.host, !host.isEmpty
        else { return nil }
        if parts.port == nil { parts.port = Server.defaultPort }
        parts.path = ""
        parts.query = nil
        parts.fragment = nil
        guard let url = parts.url else { return nil }
        baseURL = url
    }

    var displayName: String {
        let host = baseURL.host ?? ""
        if let port = baseURL.port { return "\(host):\(port)" }
        return host
    }

    var streamURL: URL { baseURL.appendingPathComponent("stream.mjpg") }

    func thumbnailURL(_ image: CapturedImage) -> URL {
        baseURL.appendingPathComponent("thumb").appendingPathComponent(image.session).appendingPathComponent(image.name)
    }

    func imageURL(_ image: CapturedImage) -> URL {
        baseURL.appendingPathComponent("img").appendingPathComponent(image.session).appendingPathComponent(image.name)
    }

    func videoURL(_ video: VideoFile) -> URL {
        baseURL.appendingPathComponent("video").appendingPathComponent(video.name)
    }
}

// MARK: - Requests

enum APIError: LocalizedError {
    case badStatus(Int)

    var errorDescription: String? {
        switch self {
        case .badStatus(let code): return "The server answered with error \(code)."
        }
    }
}

struct API {
    let server: Server

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    private func get<T: Decodable>(_ path: String, query: String? = nil) async throws -> T {
        var url = server.baseURL.appendingPathComponent(path)
        if let query, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            parts.query = query
            url = parts.url ?? url
        }
        let (data, response) = try await API.session.data(from: url)
        try API.check(response)
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func post(_ path: String, body: [String: String] = [:]) async throws -> ActionResult {
        var request = URLRequest(url: server.baseURL.appendingPathComponent(path))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await API.session.data(for: request)
        try API.check(response)
        return try JSONDecoder().decode(ActionResult.self, from: data)
    }

    private static func check(_ response: URLResponse) throws {
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw APIError.badStatus(http.statusCode)
        }
    }

    func state(refreshCameras: Bool = false) async throws -> ServerState {
        try await get("api/state", query: refreshCameras ? "refresh=1" : nil)
    }

    func images() async throws -> [CapturedImage] { try await get("api/images") }

    func videos() async throws -> [VideoFile] { try await get("api/videos") }

    func selectCamera(_ id: String) async throws -> ActionResult { try await post("api/camera", body: ["id": id]) }

    func start() async throws -> ActionResult { try await post("api/start") }

    func stop() async throws -> ActionResult { try await post("api/stop") }

    /// Downloads a finished video into the app's temporary folder and returns where it is.
    func download(_ video: VideoFile) async throws -> URL {
        let (temp, response) = try await API.session.download(from: server.videoURL(video))
        try API.check(response)
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent(video.name)
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: temp, to: destination)
        return destination
    }
}
