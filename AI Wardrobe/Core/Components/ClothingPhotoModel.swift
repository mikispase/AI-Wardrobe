import ImageIO
import Observation
import UIKit

@Observable
final class ClothingPhotoModel {
    private(set) var photo: UIImage?

    func load(_ url: URL?) async {
        guard !Task.isCancelled else { return }
        photo = nil
        guard let url else { return }
        let rendered = await Task.detached(priority: .userInitiated) { thumbnail(at: url) }.value
        guard !Task.isCancelled, let rendered else { return }
        photo = UIImage(cgImage: rendered)
    }
}

private nonisolated func thumbnail(at url: URL) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(source, 0, [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: 1000
    ] as CFDictionary)
}
