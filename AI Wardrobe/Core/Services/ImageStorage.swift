import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

protocol ImageStoring {
    func write(_ data: Data, extension fileExtension: String) throws -> String
    func remove(_ path: String)
    func url(for path: String) -> URL
}

struct LocalImageStorage: ImageStoring {
    let directory: URL

    func write(_ data: Data, extension fileExtension: String) throws -> String {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let path = UUID().uuidString + "." + fileExtension
        try data.write(to: url(for: path), options: .atomic)
        return path
    }

    func remove(_ path: String) {
        try? FileManager.default.removeItem(at: url(for: path))
    }

    func url(for path: String) -> URL {
        directory.appending(path: URL(filePath: path).lastPathComponent)
    }
}

enum PhotoProcessingError: LocalizedError {
    case unreadable
    var errorDescription: String? { AppLanguage.current.resolve("This photo could not be read.") }
}

enum PhotoEncoding {
    nonisolated static func normalize(_ data: Data) throws -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 1600
              ] as CFDictionary) else { throw PhotoProcessingError.unreadable }
        return try encode(image, type: .jpeg)
    }

    nonisolated static func encode(_ image: CGImage, type: UTType) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)
        else { throw PhotoProcessingError.unreadable }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw PhotoProcessingError.unreadable }
        return data as Data
    }
}
