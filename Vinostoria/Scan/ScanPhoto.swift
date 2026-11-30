import Foundation
import ImageIO
import UniformTypeIdentifiers

enum ScanMode: Hashable, Sendable {
    case bottle
    case label
}

struct ScanPhoto: Identifiable, Sendable {
    enum PreparationError: Error, Equatable {
        case invalidImage
        case encodingFailed
        case tooLarge
    }

    let id: UUID
    let ownerID: UUID
    let mode: ScanMode
    let jpegData: Data

    var saveDraft: RecordSaveDraft {
        RecordSaveDraft(id: id, ownerID: ownerID)
    }

    private static let longestEdge = 2560
    private static let maximumUploadBytes = 20 * 1024 * 1024

    private enum Source: Sendable {
        case data(Data)
        case file(URL)

        func open() -> CGImageSource? {
            let options = [kCGImageSourceShouldCache: false] as CFDictionary
            return switch self {
            case .data(let data): CGImageSourceCreateWithData(data as CFData, options)
            case .file(let url): CGImageSourceCreateWithURL(url as CFURL, options)
            }
        }
    }

    private init(ownerID: UUID, mode: ScanMode, jpegData: Data) {
        id = UUID()
        self.ownerID = ownerID
        self.mode = mode
        self.jpegData = jpegData
    }

    static func prepare(_ source: Data, ownerID: UUID, mode: ScanMode) async throws -> ScanPhoto {
        try await prepare(source: .data(source), ownerID: ownerID, mode: mode)
    }

    static func prepare(file: URL, ownerID: UUID, mode: ScanMode) async throws -> ScanPhoto {
        try await prepare(source: .file(file), ownerID: ownerID, mode: mode)
    }

    private static func prepare(source: Source, ownerID: UUID, mode: ScanMode) async throws -> ScanPhoto {
        try Task.checkCancellation()
        let encoding = Task.detached(priority: .userInitiated) {
            let jpegData = try encodeImage(source)
            return ScanPhoto(ownerID: ownerID, mode: mode, jpegData: jpegData)
        }
        return try await withTaskCancellationHandler {
            let photo = try await encoding.value
            try Task.checkCancellation()
            return photo
        } onCancel: {
            encoding.cancel()
        }
    }

    private static func encodeImage(_ input: Source) throws -> Data {
        try Task.checkCancellation()
        guard let source = input.open(),
              let identifier = CGImageSourceGetType(source),
              let type = UTType(identifier as String),
              type.conforms(to: .image), !type.conforms(to: .svg),
              CGImageSourceGetCount(source) > 0 else { throw PreparationError.invalidImage }

        let imageOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: longestEdge
        ] as CFDictionary
        let primaryImage = CGImageSourceGetPrimaryImageIndex(source)
        guard CGImageSourceGetStatusAtIndex(source, primaryImage) == .statusComplete,
              let image = CGImageSourceCreateThumbnailAtIndex(source, primaryImage, imageOptions) else {
            throw PreparationError.invalidImage
        }

        try Task.checkCancellation()
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw PreparationError.encodingFailed
        }
        let jpegOptions = [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary
        CGImageDestinationAddImage(destination, image, jpegOptions)
        guard CGImageDestinationFinalize(destination) else { throw PreparationError.encodingFailed }
        guard output.length <= maximumUploadBytes else { throw PreparationError.tooLarge }
        return output as Data
    }
}
