import AppKit
import ImageIO
import SwiftUI

/// A small video picture. Images are decoded straight to thumbnail size, so a big
/// 1280×720 picture costs about 150 KB of memory instead of 3.7 MB.
struct Thumbnail: View {
    let url: URL?
    var isPlaylist = false
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "play.rectangle").foregroundStyle(.tertiary)
            }
            if isPlaylist {
                Image(systemName: "list.bullet")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(4)
                    .background(.black.opacity(0.55), in: .rect(cornerRadius: 4))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(4)
            }
        }
        .clipShape(.rect(cornerRadius: 8, style: .continuous))
        .task(id: url) {
            image = await ThumbnailLoader.image(for: url)
        }
    }
}

enum ThumbnailLoader {
    private static let cache: NSCache<NSURL, NSImage> = {
        let cache = NSCache<NSURL, NSImage>()
        cache.countLimit = 24
        return cache
    }()

    static func image(for url: URL?) async -> NSImage? {
        // Only web pictures: a page could point its preview image at a file on this Mac.
        guard let url, ["http", "https"].contains(url.scheme?.lowercased()) else { return nil }
        if let cached = cache.object(forKey: url as NSURL) { return cached }
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let small = await Task.detached(priority: .utility, operation: { downsample(data) }).value else { return nil }
        let image = NSImage(cgImage: small, size: .zero)
        cache.setObject(image, forKey: url as NSURL)
        return image
    }

    /// Big enough for the largest thumbnail (104 pt wide) on a Retina screen.
    nonisolated private static func downsample(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 240,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary)
    }
}
