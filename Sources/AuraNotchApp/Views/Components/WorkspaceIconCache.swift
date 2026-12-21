import AppKit

@MainActor
enum WorkspaceIconCache {
    static let shared = IconCacheBox()

    @MainActor
    final class IconCacheBox {
        private let cache: NSCache<NSString, NSImage> = {
            let c = NSCache<NSString, NSImage>()
            c.countLimit = 256
            return c
        }()

        func icon(forFile path: String) -> NSImage {
            let key = path as NSString
            if let cached = cache.object(forKey: key) {
                return cached
            }
            let image = NSWorkspace.shared.icon(forFile: path)
            cache.setObject(image, forKey: key)
            return image
        }

        func clear() {
            cache.removeAllObjects()
        }
    }
}
