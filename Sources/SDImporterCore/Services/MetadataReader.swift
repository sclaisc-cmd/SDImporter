import AVFoundation
import Foundation
import ImageIO

public struct MediaMetadata: Equatable {
    public let captureDate: Date
    public let cameraModel: String?

    public init(captureDate: Date, cameraModel: String?) {
        self.captureDate = captureDate
        self.cameraModel = cameraModel
    }
}

public final class MetadataReader {
    private static let exifDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter
    }()

    public init() {}

    public func readMetadata(for url: URL, kind: MediaKind) -> MediaMetadata {
        let fallbackDate = Self.fileModificationDate(for: url) ?? Date()

        switch kind {
        case .raw, .still:
            if let imageMeta = readImageMetadata(for: url) {
                return MediaMetadata(
                    captureDate: imageMeta.captureDate ?? fallbackDate,
                    cameraModel: imageMeta.cameraModel
                )
            }
            return MediaMetadata(captureDate: fallbackDate, cameraModel: nil)
        case .video:
            let videoDate = readVideoCreationDate(for: url)
            return MediaMetadata(captureDate: videoDate ?? fallbackDate, cameraModel: nil)
        }
    }

    private func readImageMetadata(for url: URL) -> (captureDate: Date?, cameraModel: String?)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return nil
        }

        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]

        var date: Date?
        if let original = exif?[kCGImagePropertyExifDateTimeOriginal] as? String {
            date = Self.parseExifDate(original)
        }
        if date == nil, let digitized = exif?[kCGImagePropertyExifDateTimeDigitized] as? String {
            date = Self.parseExifDate(digitized)
        }
        if date == nil, let modified = tiff?[kCGImagePropertyTIFFDateTime] as? String {
            date = Self.parseExifDate(modified)
        }

        let model = (tiff?[kCGImagePropertyTIFFModel] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return (date, model?.isEmpty == true ? nil : model)
    }

    private final class DateBox: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: Date?

        func set(_ date: Date?) {
            lock.lock()
            stored = date
            lock.unlock()
        }

        func get() -> Date? {
            lock.lock()
            defer { lock.unlock() }
            return stored
        }
    }

    private func readVideoCreationDate(for url: URL) -> Date? {
        let asset = AVURLAsset(url: url)
        let semaphore = DispatchSemaphore(value: 0)
        let box = DateBox()

        Task {
            if let item = try? await asset.load(.creationDate) {
                box.set(try? await item.load(.dateValue))
            }
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + 2.0)
        return box.get()
    }

    private static func parseExifDate(_ string: String) -> Date? {
        let cleaned = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.count >= 19 else { return nil }
        return exifDateFormatter.date(from: String(cleaned.prefix(19)))
    }

    public static func fileModificationDate(for url: URL) -> Date? {
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .creationDateKey])
        return values?.contentModificationDate ?? values?.creationDate
    }
}
