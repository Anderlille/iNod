import Foundation

public enum ForumImageRequest {
    public static func make(url: URL, sendsReferer: Bool = true) -> URLRequest {
        var request = URLRequest(url: url)
        // The forum's own image host needs the site referer; a third-party host can refuse it.
        if sendsReferer {
            request.setValue(NodeSeekRoute.origin.absoluteString + "/", forHTTPHeaderField: "Referer")
        }
        request.setValue("image/avif,image/webp,image/apng,image/svg+xml,image/*,*/*;q=0.8", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 25
        request.cachePolicy = .reloadIgnoringLocalCacheData
        return request
    }
}
