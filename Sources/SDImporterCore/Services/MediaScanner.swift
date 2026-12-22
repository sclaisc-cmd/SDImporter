import Foundation

public final class MediaScanner {
    private let metadataReader: MetadataReader
    private let fileManager: FileManager

    private static let ignoredNames: Set<String> = [
        ".DS_Store",
        ".Spotlight-V100",
        ".Trashes",
        ".fseventsd"
    ]

    public init(
        metadataReader: MetadataReader = MetadataReader(),
        fileManager: FileManager = .default
    ) {
        self.metadataReader = metadataReader
        self.fileManager = fileManager
    }

    /// Scans a mounted SD card volume or an arbitrary user-selected folder and groups RAW+JPG pairs into MediaShots.
    public func scan(sourceURL: URL, includeVideos: Bool = true) -> [MediaShot] {
        let roots = resolveSearchRoots(for: sourceURL)
        var discovered: [MediaItem] = []

        for root in roots {
            guard let enumerator = fileManager.enumerator(
                at: root,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .isHiddenKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else {
                continue
            }

            for case let fileURL as URL in enumerator {
                let name = fileURL.lastPathComponent
                if Self.ignoredNames.contains(name) || name.hasPrefix("._") || name.hasPrefix(".") {
                    continue
                }

                guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                      values.isRegularFile == true else {
                    continue
                }

                guard let kind = MediaKind.classify(extension: fileURL.pathExtension) else {
                    continue
                }
                if kind == .video && !includeVideos {
                    continue
                }

                let fileSize = Int64(values.fileSize ?? 0)
                let metadata = metadataReader.readMetadata(for: fileURL, kind: kind)
                let fingerprint = DuplicateDetector.computeFingerprint(for: fileURL, fileSize: fileSize)

                discovered.append(
                    MediaItem(
                        url: fileURL,
                        kind: kind,
                        fileSize: fileSize,
                        captureDate: metadata.captureDate,
                        cameraModel: metadata.cameraModel,
                        fingerprint: fingerprint
                    )
                )
            }
        }

        return groupIntoShots(discovered)
    }

    /// Groups items sharing the same parent directory and stem (case-insensitive) into paired RAW+JPG shots.
    public func groupIntoShots(_ items: [MediaItem]) -> [MediaShot] {
        var shots: [MediaShot] = []

        struct GroupKey: Hashable {
            let parentPath: String
            let lowerStem: String
        }

        var photoGroups: [GroupKey: (raws: [MediaItem], stills: [MediaItem])] = [:]

        for item in items {
            if item.kind == .video {
                shots.append(
                    MediaShot(
                        id: item.url.path,
                        videoFile: item,
                        captureDate: item.captureDate,
                        originalStem: item.originalStem,
                        cameraModel: item.cameraModel
                    )
                )
                continue
            }

            let key = GroupKey(
                parentPath: item.url.deletingLastPathComponent().path,
                lowerStem: item.originalStem.lowercased()
            )
            var entry = photoGroups[key] ?? (raws: [], stills: [])
            if item.kind == .raw {
                entry.raws.append(item)
            } else {
                entry.stills.append(item)
            }
            photoGroups[key] = entry
        }

        for (key, group) in photoGroups {
            let sortedRaws = group.raws.sorted { $0.originalFilename < $1.originalFilename }
            let sortedStills = group.stills.sorted { $0.originalFilename < $1.originalFilename }
            let maxCount = max(sortedRaws.count, sortedStills.count)

            for index in 0..<maxCount {
                let raw = index < sortedRaws.count ? sortedRaws[index] : nil
                let still = index < sortedStills.count ? sortedStills[index] : nil
                guard raw != nil || still != nil else { continue }

                // Prefer RAW capture date/model so paired RAW+JPG always stay aligned.
                let primary = raw ?? still!
                let shotID = "\(key.parentPath)/\(key.lowerStem)#\(index)"

                shots.append(
                    MediaShot(
                        id: shotID,
                        rawFile: raw,
                        stillFile: still,
                        captureDate: primary.captureDate,
                        originalStem: primary.originalStem,
                        cameraModel: primary.cameraModel ?? still?.cameraModel
                    )
                )
            }
        }

        return shots.sorted {
            if $0.captureDate != $1.captureDate {
                return $0.captureDate < $1.captureDate
            }
            return $0.originalStem.localizedCaseInsensitiveCompare($1.originalStem) == .orderedAscending
        }
    }

    private func resolveSearchRoots(for sourceURL: URL) -> [URL] {
        let candidates = [
            "DCIM",
            "PRIVATE/M4ROOT",
            "MP_ROOT",
            "AVCHD/BDMV/STREAM",
            "PRIVATE/AVCHD/BDMV/STREAM"
        ].map { sourceURL.appendingPathComponent($0, isDirectory: true) }

        let existingCameraDirs = candidates.filter { url in
            var isDir: ObjCBool = false
            return fileManager.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
        }

        return existingCameraDirs.isEmpty ? [sourceURL] : existingCameraDirs
    }
}
