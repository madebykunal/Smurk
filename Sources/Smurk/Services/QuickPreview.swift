import Foundation

/// Gets a title and picture for a link in a fraction of a second, so Smurk can show
/// something right away while the full lookup runs in the background.
nonisolated enum QuickPreview {
    struct Result: Sendable {
        var title: String
        var author: String?
        var thumbnail: URL?
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 4
        config.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15",
            "Accept-Language": "en",
        ]
        return URLSession(configuration: config)
    }()

    static func fetch(_ url: URL) async -> Result? {
        let host = url.host()?.lowercased() ?? ""
        if host.hasSuffix("youtube.com") || host == "youtu.be" {
            return await youtube(url)
        }
        return await openGraph(url)
    }

    /// YouTube’s public oEmbed endpoint answers in ~100 ms.
    private static func youtube(_ url: URL) async -> Result? {
        var link = URLComponents(url: url, resolvingAgainstBaseURL: false)
        if link?.host?.hasPrefix("music.") == true { link?.host = "www.youtube.com" }
        guard let link = link?.url?.absoluteString,
              var endpoint = URLComponents(string: "https://www.youtube.com/oembed") else { return nil }
        endpoint.queryItems = [.init(name: "format", value: "json"), .init(name: "url", value: link)]
        guard let request = endpoint.url,
              let (data, response) = try? await session.data(from: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let title = json["title"] as? String else { return nil }
        return Result(title: title, author: json["author_name"] as? String,
                      thumbnail: (json["thumbnail_url"] as? String).flatMap(URL.init(string:)))
    }

    /// Reads the page’s share-preview tags (og:title / og:image), which almost every video site has.
    private static func openGraph(_ url: URL) async -> Result? {
        guard let (bytes, response) = try? await session.bytes(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              (response.mimeType ?? "text/html").contains("html") else { return nil }
        // The tags live in <head>: stop reading there, and never read more than 300 KB.
        let headEnd = Data("</head>".utf8)
        var data = Data()
        data.reserveCapacity(64 << 10)
        do {
            for try await byte in bytes {
                data.append(byte)
                if data.count >= 300_000 { break }
                if data.count % 8192 == 0,
                   let end = data.range(of: headEnd, in: max(0, data.count - 8199)..<data.count) {
                    data.removeSubrange(end.upperBound...)
                    break
                }
            }
        } catch {
            if data.isEmpty { return nil }
        }
        if let end = data.range(of: headEnd) { data.removeSubrange(end.upperBound...) }
        let html = String(decoding: data, as: UTF8.self)
        let title = meta("og:title", in: html) ?? meta("twitter:title", in: html) ?? tag("title", in: html)
        guard let title, !title.isEmpty else { return nil }
        let image = meta("og:image", in: html) ?? meta("twitter:image", in: html)
        return Result(title: title, author: meta("og:site_name", in: html),
                      thumbnail: image.flatMap { URL(string: $0, relativeTo: url)?.absoluteURL })
    }

    private static func meta(_ name: String, in html: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: name)
        let patterns = [
            "<meta[^>]+(?:property|name)=[\"']\(escaped)[\"'][^>]*content=[\"']([^\"']*)[\"']",
            "<meta[^>]+content=[\"']([^\"']*)[\"'][^>]*(?:property|name)=[\"']\(escaped)[\"']",
        ]
        for pattern in patterns {
            if let value = firstMatch(pattern, in: html) { return decodeEntities(value) }
        }
        return nil
    }

    private static func tag(_ name: String, in html: String) -> String? {
        firstMatch("<\(name)[^>]*>([^<]+)</\(name)>", in: html).map(decodeEntities)
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeEntities(_ s: String) -> String {
        var out = s
        for (entity, char) in [("&amp;", "&"), ("&quot;", "\""), ("&#39;", "'"), ("&#x27;", "'"), ("&apos;", "'"), ("&lt;", "<"), ("&gt;", ">")] {
            out = out.replacingOccurrences(of: entity, with: char)
        }
        return out
    }
}
