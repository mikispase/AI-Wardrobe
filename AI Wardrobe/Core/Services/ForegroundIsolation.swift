import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

protocol ForegroundIsolating {
    func isolate(_ photo: Data) async throws -> Data?
}

struct VisionForegroundIsolation: ForegroundIsolating {
    nonisolated func isolate(_ photo: Data) async throws -> Data? {
        try Task.checkCancellation()
        guard let source = CGImageSourceCreateWithData(photo as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let handler = ImageRequestHandler(image, orientation: .up)
        guard let observation = try await handler.perform(GenerateForegroundInstanceMaskRequest()) else { return nil }
        try Task.checkCancellation()
        let center = observation.instanceAtPoint(NormalizedPoint(x: 0.5, y: 0.5))
            .intersection(observation.allInstances)
        let instances = center.isEmpty && observation.allInstances.count == 1 ? observation.allInstances : center
        guard !instances.isEmpty else { return nil }
        let buffer = try observation.generateMaskedImage(for: instances, imageFrom: handler, croppedToInstancesExtent: true)
        let cutout = CIImage(cvPixelBuffer: buffer)
        guard !cutout.extent.isEmpty,
              let rendered = CIContext().createCGImage(cutout, from: cutout.extent) else { return nil }
        try Task.checkCancellation()
        return try PhotoEncoding.encode(rendered, type: .png)
    }
}
