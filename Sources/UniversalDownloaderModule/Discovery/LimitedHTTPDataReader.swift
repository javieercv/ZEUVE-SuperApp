import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Recibe bloques del transporte y decide si acepta el cuerpo antes de descargarlo.
final class LimitedHTTPDataReader: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private let maximumBytes: Int
    private let limitError: any Error & Sendable
    private let accepts: @Sendable (URLResponse) throws -> Bool
    private var continuation: CheckedContinuation<(Data, URLResponse), Error>?
    private var task: URLSessionDataTask?
    private var response: URLResponse?
    private var data = Data()
    private var cancelled = false

    private let proxy: DownloadSessionProxy?

    private init(maximumBytes: Int, limitError: any Error & Sendable, proxy: DownloadSessionProxy?, accepts: @escaping @Sendable (URLResponse) throws -> Bool) {
        self.proxy = proxy
        self.maximumBytes = maximumBytes
        self.limitError = limitError
        self.accepts = accepts
    }

    static func read(
        request: URLRequest,
        session: URLSession,
        maximumBytes: Int,
        limitError: any Error & Sendable,
        proxy: DownloadSessionProxy? = nil,
        accepts: @escaping @Sendable (URLResponse) throws -> Bool
    ) async throws -> (Data, URLResponse) {
        let reader = LimitedHTTPDataReader(maximumBytes: maximumBytes, limitError: limitError, proxy: proxy, accepts: accepts)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                reader.start(request: request, session: session, continuation: continuation)
            }
        } onCancel: { reader.cancel() }
    }

    private func start(request: URLRequest, session: URLSession, continuation: CheckedContinuation<(Data, URLResponse), Error>) {
        lock.lock()
        guard !cancelled else {
            lock.unlock()
            continuation.resume(throwing: CancellationError())
            return
        }
        self.continuation = continuation
        let task = session.dataTask(with: proxy?.authorizing(request) ?? request)
        task.delegate = self
        self.task = task
        task.resume()
        lock.unlock()
    }

    private func cancel() {
        lock.lock()
        cancelled = true
        let task = task
        lock.unlock()
        finish(.failure(CancellationError()))
        task?.cancel()
    }

    private func finish(_ result: Result<(Data, URLResponse), Error>) {
        lock.lock()
        let continuation = continuation
        self.continuation = nil
        task = nil
        data = Data()
        lock.unlock()
        continuation?.resume(with: result)
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(proxy?.authorizing(request) ?? request)
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let (disposition, credential) = DownloadSessionProxy.respond(to: challenge, credentials: proxy?.credentials)
        completionHandler(disposition, credential)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        do {
            guard try accepts(response) else {
                finish(.success((Data(), response)))
                completionHandler(.cancel)
                return
            }
            if let http = response as? HTTPURLResponse,
               let rawLength = http.value(forHTTPHeaderField: "Content-Length")?.trimmingCharacters(in: .whitespaces),
               !rawLength.isEmpty, rawLength.utf8.allSatisfy({ (48...57).contains($0) }),
               UInt64(rawLength).map({ $0 > UInt64(max(0, maximumBytes)) }) ?? true {
                throw limitError
            }
            guard response.expectedContentLength <= Int64(maximumBytes) else { throw limitError }
            lock.lock()
            self.response = response
            let active = continuation != nil
            lock.unlock()
            completionHandler(active ? .allow : .cancel)
        } catch {
            finish(.failure(error))
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
        lock.lock()
        guard continuation != nil else { lock.unlock(); return }
        guard chunk.count <= maximumBytes - data.count else {
            lock.unlock()
            finish(.failure(limitError))
            dataTask.cancel()
            return
        }
        data.append(chunk)
        lock.unlock()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let response = response
        let data = data
        let cancelled = cancelled
        lock.unlock()
        if cancelled { finish(.failure(CancellationError())) }
        else if let error { finish(.failure(error)) }
        else if let response { finish(.success((data, response))) }
        else { finish(.failure(URLError(.badServerResponse))) }
    }
}
