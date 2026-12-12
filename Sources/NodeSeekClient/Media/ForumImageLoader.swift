import NodeSeekCore
import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers
import WebKit

public actor ForumImageLoader {
    public static let shared = ForumImageLoader()
    private static let byteLimit = 24_000_000

    public enum Size: Hashable, Sendable {
        case full
        case thumbnail

        fileprivate var maxPixels: Int {
            // The 76-point NodeImage row needs at most 228 pixels at 3× scale.
            self == .thumbnail ? 240 : 1600
        }
    }

    private struct Key: Hashable {
        let url: URL
        let size: Size
    }

    private struct Download {
        let id: UUID
        let task: Task<Void, Never>
        var waiters: [UUID: CheckedContinuation<CGImage, Error>]
    }

    private let session: URLSession
    private var cache: [Key: CGImage] = [:]
    private var recent: [Key] = []
    private var cachedBytes = 0
    private var pending: [Key: Download] = [:]

    init(session: URLSession? = nil) {
        if let session { self.session = session }
        else {
            let configuration = URLSessionConfiguration.default
            configuration.urlCache = URLCache(memoryCapacity: 8_000_000, diskCapacity: 64_000_000,
                directory: URL.cachesDirectory.appending(path: "ForumImagesHTTP", directoryHint: .isDirectory))
            self.session = URLSession(configuration: configuration)
        }
    }

    public func load(_ url: URL, size: Size = .full, prioritized: Bool = false) async throws -> CGImage {
        guard ["https", "http"].contains(url.scheme?.lowercased() ?? "") else { throw SiteError.invalidResponse }
        try Task.checkCancellation()
        let key = Key(url: url, size: size)
        if let image = cache[key] {
            recent.removeAll { $0 == key }
            recent.append(key)
            return image
        }

        let waiterID = UUID()
        let image: CGImage = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard !Task.isCancelled else {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                if pending[key] != nil {
                    pending[key]?.waiters[waiterID] = continuation
                } else {
                    let id = UUID()
                    let task = Task(priority: prioritized ? .userInitiated : .utility) {
                        let result: Result<CGImage, Error>
                        do { result = .success(try await download(key, prioritized: prioritized)) }
                        catch { result = .failure(error) }
                        finish(key, id: id, result: result)
                    }
                    pending[key] = Download(id: id, task: task, waiters: [waiterID: continuation])
                }
            }
        } onCancel: {
            Task { await self.cancel(key, waiterID: waiterID) }
        }
        try Task.checkCancellation()
        return image
    }

    private func cancel(_ key: Key, waiterID: UUID) {
        guard let waiter = pending[key]?.waiters.removeValue(forKey: waiterID) else { return }
        if pending[key]?.waiters.isEmpty == true {
            pending.removeValue(forKey: key)?.task.cancel()
        }
        waiter.resume(throwing: CancellationError())
    }

    private func finish(_ key: Key, id: UUID, result: Result<CGImage, Error>) {
        guard pending[key]?.id == id, let download = pending.removeValue(forKey: key) else { return }
        if case .success(let image) = result {
            let cost = image.bytesPerRow * image.height
            if cost <= Self.byteLimit {
                while recent.count >= 12 || cachedBytes + cost > Self.byteLimit {
                    if let removed = cache.removeValue(forKey: recent.removeFirst()) {
                        cachedBytes -= removed.bytesPerRow * removed.height
                    }
                }
                cache[key] = image
                recent.append(key)
                cachedBytes += cost
            }
        }
        for waiter in download.waiters.values { waiter.resume(with: result) }
    }

    public struct OriginalImage: Sendable {
        public let data: Data
        public let type: UTType
    }

    public func originalImage(for url: URL) async throws -> OriginalImage {
        try await ImageWorkLimiter.load(prioritized: true) { [session] in
            try await Self.imageData(for: url, session: session, cachePolicy: .returnCacheDataElseLoad)
        } decode: { data in
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  CGImageSourceGetCount(source) > 0, let identifier = CGImageSourceGetType(source),
                  let type = UTType(identifier as String), type.conforms(to: .image) else {
                throw SiteError.message("无法读取图片文件。")
            }
            return OriginalImage(data: data, type: type)
        }
    }

    private static func imageData(for url: URL, session: URLSession,
                                  cachePolicy: URLRequest.CachePolicy = .useProtocolCachePolicy) async throws -> Data {
        guard ["https", "http"].contains(url.scheme?.lowercased() ?? "") else { throw SiteError.invalidResponse }
        #if DEBUG
        if let data = try UITestNetwork.media(for: url) { return data }
        #endif
        var request = ForumImageRequest.make(url: url)
        request.cachePolicy = cachePolicy
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 20_000_000 else {
            throw SiteError.message("图片暂时无法加载，请重试。")
        }
        return data
    }

    private func download(_ key: Key, prioritized: Bool) async throws -> CGImage {
        try await ImageWorkLimiter.load(prioritized: prioritized) { [session] in
            try await Self.imageData(for: key.url, session: session)
        } decode: { data in
            if Self.looksLikeSVG(data) { return try await Self.rasterizeSVG(data, maxPixels: key.size.maxPixels) }
            if let image = Self.decodeRaster(data, maxPixels: key.size.maxPixels) { return image }
            throw SiteError.message("图片暂时无法加载，请重试。")
        }
    }

    private static func decodeRaster(_ data: Data, maxPixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary)
    }

    /// Whether the bytes start an SVG document, allowing a byte order mark, an XML declaration or comments.
    private static func looksLikeSVG(_ data: Data) -> Bool {
        let head = String(decoding: data.prefix(2048), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}")))
        return head.hasPrefix("<") && head.lowercased().contains("<svg")
    }

    /// Draws an SVG with WebKit and returns the picture at the requested size.
    @MainActor
    private static func rasterizeSVG(_ data: Data, maxPixels: Int) async throws -> CGImage {
        let svg = String(decoding: data, as: UTF8.self)
        let html = """
        <!doctype html><html><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>html,body{margin:0;padding:0;background:transparent;overflow:visible}svg{display:block;max-width:none}</style>
        </head><body>\(svg)</body></html>
        """
        // Measure at a generous width: forcing the SVG to the web view's width can reflow text inside a
        // foreignObject and push it outside the drawing. The snapshot is then scaled to the image's own size.
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1200, height: 1200))
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        let waiter = SVGLoadWaiter()
        webView.navigationDelegate = waiter
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            waiter.continuation = continuation
            webView.loadHTMLString(html, baseURL: nil)
        }
        // The drawing's own size decides the canvas, so a wide banner and a square icon both keep their shape.
        let measured = try await webView.evaluateJavaScript("""
        (() => {
            const s = document.querySelector('svg');
            if (!s) return null;
            const r = s.getBoundingClientRect(), v = s.viewBox.baseVal;
            const flexible = name => !s.getAttribute(name) || /%$|^auto$/.test(s.getAttribute(name));
            let w = r.width, h = r.height;
            if (v.width > 0 && v.height > 0) {
                if (flexible('height')) h = w * v.height / v.width;
                else if (flexible('width')) w = h * v.width / v.height;
            }
            if (!(w > 0 && h > 0)) return null;
            // Freeze the measured CSS geometry before changing the viewport. Scale the entire
            // drawing, including fixed-size foreignObjects, instead of cropping a smaller rect.
            const scale = Math.min(1, \(maxPixels) / Math.max(w, h));
            s.style.width = w + 'px';
            s.style.height = h + 'px';
            s.style.transformOrigin = '0 0';
            s.style.transform = 'scale(' + scale + ')';
            return [w * scale, h * scale];
        })()
        """)
        guard let values = measured as? [NSNumber], values.count == 2,
              values.allSatisfy({ $0.doubleValue > 0 && $0.doubleValue.isFinite }) else {
            throw SiteError.invalidResponse
        }
        let canvas = CGSize(width: max(1, values[0].doubleValue.rounded()),
                            height: max(1, values[1].doubleValue.rounded()))
        webView.frame = CGRect(origin: .zero, size: canvas)
        let configuration = WKSnapshotConfiguration()
        configuration.rect = webView.bounds
        configuration.snapshotWidth = NSNumber(value: Double(canvas.width))
        let snapshot = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<UIImage, Error>) in
            webView.takeSnapshot(with: configuration) { image, error in
                if let image { continuation.resume(returning: image) }
                else { continuation.resume(throwing: error ?? SiteError.message("图片暂时无法加载，请重试。")) }
            }
        }
        guard let image = snapshot.cgImage else { throw SiteError.message("图片暂时无法加载，请重试。") }
        return image
    }
}

/// Resumes once the SVG document has finished loading, whichever way the load ends.
@MainActor
private final class SVGLoadWaiter: NSObject, WKNavigationDelegate {
    var continuation: CheckedContinuation<Void, Never>?

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { resume() }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { resume() }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { resume() }

    private func resume() {
        continuation?.resume()
        continuation = nil
    }
}
