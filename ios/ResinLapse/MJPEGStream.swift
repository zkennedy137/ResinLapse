import UIKit

/// Plays the computer's live camera feed (an MJPEG stream) and publishes each frame.
/// Use from the main thread.
final class MJPEGStream: ObservableObject {
    @Published private(set) var image: UIImage?

    private var connection: MJPEGConnection?
    private var url: URL?

    func start(url: URL) {
        if self.url == url, connection != nil { return }
        stop()
        self.url = url
        open()
    }

    func stop() {
        connection?.cancel()
        connection = nil
        url = nil
    }

    private func open() {
        guard let url else { return }
        let conn = MJPEGConnection()
        conn.onFrame = { [weak self, weak conn] frame in
            DispatchQueue.main.async {
                guard let self, let conn, self.connection === conn else { return }
                self.image = frame
            }
        }
        conn.onEnd = { [weak self, weak conn] in
            // The stream dropped (computer asleep, Wi-Fi blip, camera idle): try again shortly.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                guard let self, let conn, self.connection === conn else { return }
                conn.cancel()
                self.connection = nil
                self.open()
            }
        }
        connection = conn
        conn.start(url: url)
    }

    deinit {
        connection?.cancel()
    }
}

/// One HTTP connection to the stream. URLSession delivers each part of a
/// multipart/x-mixed-replace response as its own "response", so a frame is complete
/// when its declared length has arrived or the next part begins.
private final class MJPEGConnection: NSObject, URLSessionDataDelegate {
    var onFrame: ((UIImage) -> Void)?
    var onEnd: (() -> Void)?

    private var session: URLSession?
    private var buffer = Data()
    private var expectedLength: Int64 = -1

    func start(url: URL) {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        let session = URLSession(configuration: config, delegate: self, delegateQueue: queue)
        self.session = session
        session.dataTask(with: url).resume()
    }

    func cancel() {
        session?.invalidateAndCancel()
        session = nil
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        flush()
        expectedLength = response.expectedContentLength
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        buffer.append(data)
        if expectedLength > 0, Int64(buffer.count) >= expectedLength { flush() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        onEnd?()
    }

    private func flush() {
        guard !buffer.isEmpty else { return }
        let data = buffer
        buffer = Data()
        if let frame = UIImage(data: data) { onFrame?(frame) }
    }
}
