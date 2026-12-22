import Foundation

public final class NamingEngine {
    private let calendar: Calendar
    private let fileManager: FileManager

    public init(
        calendar: Calendar = .current,
        fileManager: FileManager = .default
    ) {
        self.calendar = calendar
        self.fileManager = fileManager
    }

    public func buildPlan(
        shots: [MediaShot],
        settings: ImportSettings,
        duplicateDetector: DuplicateDetector
    ) -> ImportPlan {
        let sortedShots = shots.sorted {
            let key0 = secondKey(for: $0.captureDate)
            let key1 = secondKey(for: $1.captureDate)
            if key0 != key1 { return key0 < key1 }
            return $0.originalStem.localizedCaseInsensitiveCompare($1.originalStem) == .orderedAscending
        }

        var secondCounters: [String: Int] = [:]
        var reservedPaths: Set<String> = []
        var operations: [PlannedFileOperation] = []
        var dayBuckets: [String: (shots: Int, paired: Int, videos: Int, files: Int)] = [:]

        var pairedCount = 0
        var videoCount = 0
        var duplicateCount = 0

        for shot in sortedShots {
            if shot.isRawPlusStillPair { pairedCount += 1 }
            if shot.videoFile != nil { videoCount += 1 }

            let dKey = dayKey(for: shot.captureDate)
            var bucket = dayBuckets[dKey] ?? (shots: 0, paired: 0, videos: 0, files: 0)
            bucket.shots += 1
            if shot.isRawPlusStillPair { bucket.paired += 1 }
            if shot.videoFile != nil { bucket.videos += 1 }

            let items = shot.allItems
            let duplicateFlags = items.map { settings.skipDuplicates && duplicateDetector.isDuplicate($0.fingerprint) }
            let allDuplicates = duplicateFlags.allSatisfy { $0 }

            if allDuplicates {
                for item in items {
                    duplicateCount += 1
                    operations.append(
                        PlannedFileOperation(
                            shotID: shot.id,
                            source: item,
                            destinationURL: settings.destinationURL.appendingPathComponent(item.originalFilename),
                            action: .skipDuplicate
                        )
                    )
                }
                dayBuckets[dKey] = bucket
                continue
            }

            let secKey = secondKey(for: shot.captureDate)
            var counter = (secondCounters[secKey] ?? 0) + 1

            let folderRelative = renderTemplate(
                settings.folderTemplate.isEmpty ? ImportSettings.defaultFolderTemplate : settings.folderTemplate,
                date: shot.captureDate,
                seq: counter,
                originalStem: shot.originalStem,
                cameraModel: shot.cameraModel,
                isFolder: true
            )
            let dateFolderURL = settings.destinationURL.appendingPathComponent(folderRelative, isDirectory: true)

            // Find a sequence number that produces no collisions for ANY file in this shot so RAW+JPG remain aligned.
            var resolvedBaseName = ""
            while true {
                let candidateBase = sanitizeFilename(
                    renderTemplate(
                        settings.filenameTemplate.isEmpty ? ImportSettings.defaultFilenameTemplate : settings.filenameTemplate,
                        date: shot.captureDate,
                        seq: counter,
                        originalStem: shot.originalStem,
                        cameraModel: shot.cameraModel,
                        isFolder: false
                    )
                )

                let candidateURLs = items.flatMap { item -> [URL] in
                    let spec = targetSpec(
                        for: item,
                        baseName: candidateBase,
                        dateFolderURL: dateFolderURL,
                        settings: settings
                    )
                    var urls = [spec.destinationURL]
                    if let orig = spec.originalBackupURL {
                        urls.append(orig)
                    }
                    return urls
                }

                let hasCollision = candidateURLs.contains { url in
                    reservedPaths.contains(url.path) || fileManager.fileExists(atPath: url.path)
                }

                if !hasCollision {
                    resolvedBaseName = candidateBase
                    for url in candidateURLs {
                        reservedPaths.insert(url.path)
                    }
                    break
                }
                counter += 1
            }

            secondCounters[secKey] = counter

            for (index, item) in items.enumerated() {
                let spec = targetSpec(
                    for: item,
                    baseName: resolvedBaseName,
                    dateFolderURL: dateFolderURL,
                    settings: settings
                )
                if duplicateFlags[index] {
                    duplicateCount += 1
                    operations.append(
                        PlannedFileOperation(
                            shotID: shot.id,
                            source: item,
                            destinationURL: spec.destinationURL,
                            action: .skipDuplicate
                        )
                    )
                } else {
                    bucket.files += 1
                    operations.append(
                        PlannedFileOperation(
                            shotID: shot.id,
                            source: item,
                            destinationURL: spec.destinationURL,
                            action: spec.action
                        )
                    )
                }
            }
            dayBuckets[dKey] = bucket
        }

        let daySummaries = dayBuckets.keys.sorted().map { key -> DayCountSummary in
            let b = dayBuckets[key]!
            return DayCountSummary(
                dateKey: key,
                shotCount: b.shots,
                pairedCount: b.paired,
                videoCount: b.videos,
                fileCount: b.files
            )
        }

        return ImportPlan(
            operations: operations,
            shotCount: sortedShots.count,
            pairedShotCount: pairedCount,
            videoCount: videoCount,
            duplicateCount: duplicateCount,
            daySummaries: daySummaries
        )
    }

    public func previewFilename(
        template: String,
        date: Date = Date(),
        seq: Int = 1,
        originalStem: String = "DSC01234",
        cameraModel: String? = "ILCE-7M4"
    ) -> String {
        sanitizeFilename(
            renderTemplate(
                template,
                date: date,
                seq: seq,
                originalStem: originalStem,
                cameraModel: cameraModel,
                isFolder: false
            )
        )
    }

    public func previewFolder(
        template: String,
        date: Date = Date(),
        seq: Int = 1,
        originalStem: String = "DSC01234",
        cameraModel: String? = "ILCE-7M4"
    ) -> String {
        renderTemplate(
            template,
            date: date,
            seq: seq,
            originalStem: originalStem,
            cameraModel: cameraModel,
            isFolder: true
        )
    }

    private func targetSpec(
        for item: MediaItem,
        baseName: String,
        dateFolderURL: URL,
        settings: ImportSettings
    ) -> (destinationURL: URL, originalBackupURL: URL?, action: FileAction) {
        let shouldConvertToDNG = settings.convertToDNG && item.kind == .raw && !item.isAlreadyDNG

        let targetDir: URL
        if settings.separateSubfolders {
            switch item.kind {
            case .raw:
                targetDir = dateFolderURL.appendingPathComponent("RAW", isDirectory: true)
            case .still:
                targetDir = dateFolderURL.appendingPathComponent("JPG", isDirectory: true)
            case .video:
                targetDir = dateFolderURL.appendingPathComponent("VIDEO", isDirectory: true)
            }
        } else {
            targetDir = dateFolderURL
        }

        if shouldConvertToDNG {
            let dngURL = targetDir.appendingPathComponent("\(baseName).dng")
            let backupURL: URL?
            if settings.dngRetentionMode == .keepOriginalSubfolder {
                backupURL = dateFolderURL
                    .appendingPathComponent("original", isDirectory: true)
                    .appendingPathComponent("\(baseName).\(item.fileExtension)")
            } else {
                backupURL = nil
            }
            return (dngURL, backupURL, .convertToDNG(keepOriginalAt: backupURL))
        } else {
            let destURL = targetDir.appendingPathComponent("\(baseName).\(item.fileExtension)")
            return (destURL, nil, .copy)
        }
    }

    public func dayKey(for date: Date) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d-%02d-%02d",
            comps.year ?? 1970,
            comps.month ?? 1,
            comps.day ?? 1
        )
    }

    private func secondKey(for date: Date) -> String {
        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(
            format: "%04d-%02d-%02d-%02d-%02d-%02d",
            comps.year ?? 1970,
            comps.month ?? 1,
            comps.day ?? 1,
            comps.hour ?? 0,
            comps.minute ?? 0,
            comps.second ?? 0
        )
    }

    private func renderTemplate(
        _ template: String,
        date: Date,
        seq: Int,
        originalStem: String,
        cameraModel: String?,
        isFolder: Bool
    ) -> String {
        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let camera = sanitizeComponent(cameraModel ?? "Camera")
        let safeOrig = sanitizeComponent(originalStem)

        let replacements: [(String, String)] = [
            ("{YYYY}", String(format: "%04d", comps.year ?? 1970)),
            ("{MM}", String(format: "%02d", comps.month ?? 1)),
            ("{DD}", String(format: "%02d", comps.day ?? 1)),
            ("{HH}", String(format: "%02d", comps.hour ?? 0)),
            ("{mm}", String(format: "%02d", comps.minute ?? 0)),
            ("{ss}", String(format: "%02d", comps.second ?? 0)),
            ("{SEQ}", String(format: "%04d", seq)),
            ("{ORIG}", safeOrig),
            ("{CAMERA}", camera)
        ]

        var result = template
        for (token, value) in replacements {
            result = result.replacingOccurrences(of: token, with: value)
        }

        if isFolder {
            let parts = result
                .split(separator: "/")
                .map { sanitizeComponent(String($0)) }
                .filter { !$0.isEmpty && $0 != "." && $0 != ".." }
            return parts.joined(separator: "/")
        }
        return result
    }

    private func sanitizeFilename(_ name: String) -> String {
        let cleaned = sanitizeComponent(name)
        return cleaned.isEmpty ? "photo" : cleaned
    }

    private func sanitizeComponent(_ value: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|\n\r\t")
        let replaced = value.components(separatedBy: forbidden).joined(separator: "-")
        return replaced.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
