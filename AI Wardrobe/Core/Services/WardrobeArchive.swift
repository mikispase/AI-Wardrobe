import Foundation
import ImageIO
import UniformTypeIdentifiers

nonisolated struct WardrobeArchiveManifest: Codable, Sendable {
    struct ClothingRecord: Codable, Sendable {
        let id: UUID
        let name: String
        let category: ClothingCategory
        let primaryColor: String
        let secondaryColors: [String]
        let style: ClothingStyle
        let seasons: [Season]
        let description: String
        let favorite: Bool
        let createdAt: Date
        var hasEnglishAnalysis: Bool?
        var photoSize: Int = 0
        var cutoutSize: Int = 0
    }

    struct OutfitRecord: Codable, Sendable {
        let id: UUID
        let name: String
        let clothingIDs: [UUID]
        let occasion: Occasion
        let description: String
        let favorite: Bool
        let createdAt: Date
    }

    struct WearRecord: Codable, Sendable {
        let outfitID: UUID
        let name: String
        let clothingIDs: [UUID]
        let clothingNames: [String]
        let dayKey: Int
        let recordedAt: Date
    }

    struct PlanRecord: Codable, Sendable {
        let outfitID: UUID
        let dayKey: Int
        let createdAt: Date
        var clothingIDs: [UUID]? = nil
        var clothingNames: [String]? = nil
    }

    var version = 1
    var clothing: [ClothingRecord]
    let outfits: [OutfitRecord]
    let history: [WearRecord]
    var plans: [PlanRecord]? = nil
}

nonisolated struct WardrobeArchivePhotos: Sendable {
    let original: URL
    let cutout: URL?
}

nonisolated struct WardrobeArchiveFile: Sendable {
    let url: URL

    var folder: URL { url.deletingLastPathComponent() }

    func remove() {
        try? FileManager.default.removeItem(at: folder)
    }
}

nonisolated struct WardrobeImportPreview: Sendable {
    let file: WardrobeArchiveFile
    let manifest: WardrobeArchiveManifest
    let payloadOffset: UInt64
}

nonisolated enum WardrobeArchiveError: LocalizedError {
    case invalidFile, unsupportedVersion, photoUnavailable

    var errorDescription: String? {
        switch self {
        case .invalidFile: AppLanguage.current.resolve("This file is not a complete AI Wardrobe backup.")
        case .unsupportedVersion: AppLanguage.current.resolve("This backup was made with a different version of AI Wardrobe.")
        case .photoUnavailable: AppLanguage.current.resolve("A wardrobe photo could not be read. Check the photo and try again.")
        }
    }
}

nonisolated enum WardrobeArchive {
    private static let signature = Data("AIWBACK1".utf8)
    private static let manifestLimit = 32 * 1024 * 1024
    private static let photoLimit = 24 * 1024 * 1024
    private static let chunkSize = 1024 * 1024

    static func export(
        _ source: WardrobeArchiveManifest, photos: [UUID: WardrobeArchivePhotos],
        temporaryDirectory: URL = FileManager.default.temporaryDirectory
    ) throws -> WardrobeArchiveFile {
        var manifest = source
        for index in manifest.clothing.indices {
            try Task.checkCancellation()
            guard let photo = photos[manifest.clothing[index].id] else { throw WardrobeArchiveError.photoUnavailable }
            manifest.clothing[index].photoSize = try photoSize(at: photo.original)
            manifest.clothing[index].cutoutSize = try photo.cutout.map(photoSize(at:)) ?? 0
        }
        try validate(manifest)
        let encoded = try JSONEncoder().encode(manifest)
        guard encoded.count <= manifestLimit else { throw WardrobeArchiveError.invalidFile }
        let file = try temporaryFile(in: temporaryDirectory)
        do {
            guard FileManager.default.createFile(atPath: file.url.path, contents: nil) else {
                throw CocoaError(.fileWriteUnknown)
            }
            let handle = try FileHandle(forWritingTo: file.url)
            defer { try? handle.close() }
            try handle.write(contentsOf: signature)
            var length = UInt64(encoded.count).bigEndian
            try handle.write(contentsOf: withUnsafeBytes(of: &length) { Data($0) })
            try handle.write(contentsOf: encoded)
            for record in manifest.clothing {
                guard let photo = photos[record.id] else { throw WardrobeArchiveError.photoUnavailable }
                try appendPhoto(at: photo.original, count: record.photoSize, to: handle)
                if let cutout = photo.cutout { try appendPhoto(at: cutout, count: record.cutoutSize, to: handle) }
            }
            try Task.checkCancellation()
            return file
        } catch {
            file.remove()
            throw error
        }
    }

    static func prepareImport(
        from source: URL, temporaryDirectory: URL = FileManager.default.temporaryDirectory
    ) throws -> WardrobeImportPreview {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        try Task.checkCancellation()
        let file = try temporaryFile(in: temporaryDirectory)
        do {
            if scoped {
                var coordinationError: NSError?
                var copyError: Error?
                NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinationError) { readable in
                    do { try copyArchive(from: readable, to: file.url) }
                    catch { copyError = error }
                }
                if let coordinationError { throw coordinationError }
                if let copyError { throw copyError }
            } else {
                try copyArchive(from: source, to: file.url)
            }
            try Task.checkCancellation()
            let handle = try FileHandle(forReadingFrom: file.url)
            defer { try? handle.close() }
            let fileSize = try handle.seekToEnd()
            try handle.seek(toOffset: 0)
            guard try readExactly(signature.count, from: handle) == signature else {
                throw WardrobeArchiveError.invalidFile
            }
            let length = try readExactly(8, from: handle).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
            guard length > 0, length <= UInt64(manifestLimit) else { throw WardrobeArchiveError.invalidFile }
            let body = try readExactly(Int(length), from: handle)
            struct Version: Decodable { let version: Int }
            guard let version = try? JSONDecoder().decode(Version.self, from: body) else {
                throw WardrobeArchiveError.invalidFile
            }
            guard version.version == 1 else { throw WardrobeArchiveError.unsupportedVersion }
            guard let manifest = try? JSONDecoder().decode(WardrobeArchiveManifest.self, from: body) else {
                throw WardrobeArchiveError.invalidFile
            }
            try validate(manifest)
            let offset = try handle.offset()
            let payloadSize = manifest.clothing.reduce(UInt64(0)) {
                $0 + UInt64($1.photoSize) + UInt64($1.cutoutSize)
            }
            guard offset + payloadSize == fileSize else { throw WardrobeArchiveError.invalidFile }
            return WardrobeImportPreview(file: file, manifest: manifest, payloadOffset: offset)
        } catch {
            file.remove()
            throw error
        }
    }

    static func restorePhotos(
        from preview: WardrobeImportPreview, adding ids: Set<UUID>, destination: URL
    ) throws -> [UUID: WardrobeArchivePhotos] {
        let input = try FileHandle(forReadingFrom: preview.file.url)
        defer { try? input.close() }
        try input.seek(toOffset: preview.payloadOffset)
        var restored: [UUID: WardrobeArchivePhotos] = [:]
        var created: [URL] = []
        do {
            for record in preview.manifest.clothing {
                try Task.checkCancellation()
                guard ids.contains(record.id) else {
                    try input.seek(toOffset: input.offset() + UInt64(record.photoSize + record.cutoutSize))
                    continue
                }
                try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
                let original = try restorePhoto(record.photoSize, type: .jpeg, from: input, to: destination)
                created.append(original)
                var cutout: URL?
                if record.cutoutSize > 0 {
                    let restoredCutout = try restorePhoto(record.cutoutSize, type: .png, from: input, to: destination)
                    created.append(restoredCutout)
                    cutout = restoredCutout
                }
                restored[record.id] = WardrobeArchivePhotos(original: original, cutout: cutout)
            }
            try Task.checkCancellation()
            return restored
        } catch {
            for url in created { try? FileManager.default.removeItem(at: url) }
            throw error
        }
    }

    private static func copyArchive(from source: URL, to destination: URL) throws {
        let values = try source.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let size = values.fileSize,
              size > signature.count + MemoryLayout<UInt64>.size else {
            throw WardrobeArchiveError.invalidFile
        }
        try FileManager.default.copyItem(at: source, to: destination)
    }

    private static func temporaryFile(in directory: URL) throws -> WardrobeArchiveFile {
        let folder = directory.appending(path: "WardrobeTransfer-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return WardrobeArchiveFile(url: folder.appending(path: "AI Wardrobe.aiwardrobe"))
    }

    private static func validate(_ manifest: WardrobeArchiveManifest) throws {
        let clothingIDs = Set(manifest.clothing.map(\.id))
        let outfits = Set(manifest.outfits.map(\.id))
        let wears = Set(manifest.history.map { "\($0.outfitID.uuidString)-\($0.dayKey)" })
        let plans = manifest.plans ?? []
        let planKeys = Set(plans.map { "\($0.outfitID.uuidString)-\($0.dayKey)" })
        guard manifest.version == 1,
              planKeys.count == plans.count,
              plans.allSatisfy({ plan in
                  if let ids = plan.clothingIDs, let names = plan.clothingNames {
                      return !ids.isEmpty && ids.count == names.count && Set(ids).count == ids.count
                  }
                  return plan.clothingIDs == nil && plan.clothingNames == nil && outfits.contains(plan.outfitID)
              }),
              clothingIDs.count == manifest.clothing.count,
              outfits.count == manifest.outfits.count,
              wears.count == manifest.history.count,
              manifest.clothing.allSatisfy({ (1...photoLimit).contains($0.photoSize) && (0...photoLimit).contains($0.cutoutSize) }),
              manifest.outfits.allSatisfy({ Set($0.clothingIDs).count == $0.clothingIDs.count && Set($0.clothingIDs).isSubset(of: clothingIDs) }),
              manifest.history.allSatisfy({ $0.clothingIDs.count == $0.clothingNames.count && Set($0.clothingIDs).count == $0.clothingIDs.count })
        else { throw WardrobeArchiveError.invalidFile }
    }

    private static func photoSize(at url: URL) throws -> Int {
        guard let attributes = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
              attributes.isRegularFile == true, let size = attributes.fileSize,
              (1...photoLimit).contains(size) else { throw WardrobeArchiveError.photoUnavailable }
        return size
    }

    private static func appendPhoto(at url: URL, count: Int, to output: FileHandle) throws {
        let photo = try FileHandle(forReadingFrom: url)
        defer { try? photo.close() }
        var remaining = count
        while remaining > 0 {
            try Task.checkCancellation()
            let bytes = try readExactly(min(remaining, chunkSize), from: photo)
            try output.write(contentsOf: bytes)
            remaining -= bytes.count
        }
        guard (try photo.read(upToCount: 1))?.isEmpty != false else { throw WardrobeArchiveError.photoUnavailable }
    }

    private static func readExactly(_ count: Int, from handle: FileHandle) throws -> Data {
        var data = Data()
        while data.count < count {
            try Task.checkCancellation()
            guard let part = try handle.read(upToCount: count - data.count), !part.isEmpty else {
                throw WardrobeArchiveError.invalidFile
            }
            data.append(part)
        }
        return data
    }

    private static func restorePhoto(_ count: Int, type: UTType, from input: FileHandle, to folder: URL) throws -> URL {
        let data = try readExactly(count, from: input)
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetType(source) as String? == type.identifier,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              (1...4096).contains(width), (1...4096).contains(height) else {
            throw WardrobeArchiveError.invalidFile
        }
        let filename = UUID().uuidString + (type == .png ? ".png" : ".jpg")
        let url = folder.appending(path: filename)
        try data.write(to: url, options: .atomic)
        return url
    }
}
