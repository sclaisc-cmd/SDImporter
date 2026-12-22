import Foundation

public enum MediaKind: String, Codable, Equatable {
    case raw
    case still
    case video

    public static let rawExtensions: Set<String> = [
        "arw", "cr2", "cr3", "nef", "nrw", "raf", "orf",
        "rw2", "pef", "srw", "dng", "3fr", "iiq", "gpr"
    ]

    public static let stillExtensions: Set<String> = [
        "jpg", "jpeg", "heic", "heif", "hif", "tif", "tiff", "png"
    ]

    public static let videoExtensions: Set<String> = [
        "mp4", "mov", "m4v", "mts", "m2ts", "avi", "insv", "braw"
    ]

    public static func classify(extension ext: String) -> MediaKind? {
        let lower = ext.lowercased()
        if rawExtensions.contains(lower) { return .raw }
        if stillExtensions.contains(lower) { return .still }
        if videoExtensions.contains(lower) { return .video }
        return nil
    }
}

public struct MediaItem: Identifiable, Equatable {
    public let id: String
    public let url: URL
    public let kind: MediaKind
    public let fileSize: Int64
    public let captureDate: Date
    public let cameraModel: String?
    public let fingerprint: String

    public var originalFilename: String {
        url.lastPathComponent
    }

    public var originalStem: String {
        url.deletingPathExtension().lastPathComponent
    }

    public var fileExtension: String {
        url.pathExtension.lowercased()
    }

    public var isAlreadyDNG: Bool {
        fileExtension == "dng"
    }

    public init(
        url: URL,
        kind: MediaKind,
        fileSize: Int64,
        captureDate: Date,
        cameraModel: String?,
        fingerprint: String
    ) {
        self.id = url.path
        self.url = url
        self.kind = kind
        self.fileSize = fileSize
        self.captureDate = captureDate
        self.cameraModel = cameraModel
        self.fingerprint = fingerprint
    }
}

/// Represents a single shutter release (optionally pairing a RAW + Still file) or a single video clip.
public struct MediaShot: Identifiable, Equatable {
    public let id: String
    public let rawFile: MediaItem?
    public let stillFile: MediaItem?
    public let videoFile: MediaItem?
    public let captureDate: Date
    public let originalStem: String
    public let cameraModel: String?

    public var allItems: [MediaItem] {
        [rawFile, stillFile, videoFile].compactMap { $0 }
    }

    public var isRawPlusStillPair: Bool {
        rawFile != nil && stillFile != nil
    }

    public init(
        id: String,
        rawFile: MediaItem? = nil,
        stillFile: MediaItem? = nil,
        videoFile: MediaItem? = nil,
        captureDate: Date,
        originalStem: String,
        cameraModel: String?
    ) {
        self.id = id
        self.rawFile = rawFile
        self.stillFile = stillFile
        self.videoFile = videoFile
        self.captureDate = captureDate
        self.originalStem = originalStem
        self.cameraModel = cameraModel
    }
}
