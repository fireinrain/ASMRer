import AppKit
import SwiftUI

/// In-memory image cache fed by URLSession (loopback media URLs need no auth).
@MainActor
final class ImageLoader {
    static let shared = ImageLoader()

    private let cache = NSCache<NSString, NSImage>()
    private var inflight: [String: Task<NSImage?, Never>] = [:]

    private init() {
        cache.countLimit = 300
    }

    func image(for url: String) async -> NSImage? {
        guard !url.isEmpty else { return nil }
        if let cached = cache.object(forKey: url as NSString) { return cached }
        if let task = inflight[url] { return await task.value }
        let task = Task<NSImage?, Never> {
            guard let target = URL(string: url),
                  let (data, _) = try? await URLSession.shared.data(from: target)
            else { return nil }
            return NSImage(data: data)
        }
        inflight[url] = task
        let image = await task.value
        inflight[url] = nil
        if let image { cache.setObject(image, forKey: url as NSString) }
        return image
    }
}

/// Fills its frame with a remote image, keeping a placeholder while loading
/// and hiding broken images (like the original webview).
struct RemoteImage: View {
    let url: String
    var contentMode: ContentMode = .fill
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            }
        }
        .clipped()
        .task(id: url) {
            image = nil
            image = await ImageLoader.shared.image(for: url)
        }
    }
}
