import Foundation

public final class ImportEngine {
    private let fileManager: FileManager
    private let dngConverter: DNGConverting
    private let duplicateDetector: DuplicateDetector

    public init(
        fileManager: FileManager = .default,
        dngConverter: DNGConverting = AdobeDNGConverter(),
        duplicateDetector: DuplicateDetector = DuplicateDetector()
    ) {
        self.fileManager = fileManager
        self.dngConverter = dngConverter
        self.duplicateDetector = duplicateDetector
    }

    public func cancelActiveConversion() {
        dngConverter.cancelCurrent()
    }

    public func execute(
        plan: ImportPlan,
        settings: ImportSettings,
        onProgress: @escaping (ImportProgress) -> Void
    ) -> ImportSummary {
        var summary = ImportSummary()
        summary.skippedDuplicateCount = plan.operations.filter {
            if case .skipDuplicate = $0.action { return true }
            return false
        }.count

        let activeOps = plan.activeOperations
        let total = activeOps.count
        var newlyImportedFingerprints: [String] = []
        var verifiedSourcesToDelete: [MediaItem] = []

        for (index, op) in activeOps.enumerated() {
            if Task.isCancelled {
                summary.wasCancelled = true
                break
            }

            let source = op.source
            let phase: String
            switch op.action {
            case .copy:
                phase = "複製中"
            case .convertToDNG:
                phase = "轉 DNG 中"
            case .skipDuplicate:
                continue
            }

            onProgress(
                ImportProgress(
                    completed: index,
                    total: total,
                    currentFilename: "\(source.originalFilename) → \(op.destinationURL.lastPathComponent)",
                    phaseDescription: phase
                )
            )

            do {
                switch op.action {
                case .copy:
                    try copyAndVerify(from: source.url, to: op.destinationURL, expectedSize: source.fileSize)
                    summary.importedCount += 1
                    newlyImportedFingerprints.append(source.fingerprint)
                    verifiedSourcesToDelete.append(source)

                case .convertToDNG(let keepOriginalURL):
                    try dngConverter.convert(
                        sourceURL: source.url,
                        destinationURL: op.destinationURL,
                        converterPath: settings.dngConverterPath,
                        compression: settings.dngCompression
                    )
                    try verifyNonEmpty(at: op.destinationURL)

                    if let backupURL = keepOriginalURL {
                        try copyAndVerify(from: source.url, to: backupURL, expectedSize: source.fileSize)
                        summary.retainedOriginalCount += 1
                    }

                    summary.convertedDNGCount += 1
                    summary.importedCount += 1
                    newlyImportedFingerprints.append(source.fingerprint)
                    verifiedSourcesToDelete.append(source)

                case .skipDuplicate:
                    break
                }
            } catch DNGConverterError.cancelled {
                summary.wasCancelled = true
                break
            } catch {
                summary.failedItems.append(
                    ImportErrorItem(
                        filename: source.originalFilename,
                        message: error.localizedDescription
                    )
                )
            }
        }

        if !newlyImportedFingerprints.isEmpty {
            duplicateDetector.markImportedBatch(newlyImportedFingerprints)
        }

        // Only delete source files after copy/conversion + verification succeeded and task was not cancelled.
        if settings.deleteSourceAfterImport && !summary.wasCancelled {
            for (idx, source) in verifiedSourcesToDelete.enumerated() {
                if Task.isCancelled {
                    summary.wasCancelled = true
                    break
                }
                onProgress(
                    ImportProgress(
                        completed: total,
                        total: total,
                        currentFilename: source.originalFilename,
                        phaseDescription: "刪除原檔中 (\(idx + 1)/\(verifiedSourcesToDelete.count))"
                    )
                )
                do {
                    try fileManager.removeItem(at: source.url)
                    summary.deletedSourceCount += 1
                } catch {
                    summary.failedDeleteItems.append(
                        ImportErrorItem(
                            filename: source.originalFilename,
                            message: error.localizedDescription
                        )
                    )
                }
            }
        }

        onProgress(
            ImportProgress(
                completed: summary.wasCancelled ? summary.importedCount : total,
                total: total,
                currentFilename: summary.wasCancelled ? "已取消" : "完成",
                phaseDescription: summary.wasCancelled ? "已取消" : "已完成"
            )
        )

        return summary
    }

    private func copyAndVerify(from sourceURL: URL, to destinationURL: URL, expectedSize: Int64) throws {
        let dir = destinationURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        if fileManager.fileExists(atPath: destinationURL.path) {
            throw NSError(
                domain: "SDImporter.ImportEngine",
                code: 1001,
                userInfo: [NSLocalizedDescriptionKey: "目標檔案已存在：\(destinationURL.lastPathComponent)"]
            )
        }
        try fileManager.copyItem(at: sourceURL, to: destinationURL)
        try verifyFileSize(at: destinationURL, expectedSize: expectedSize)
    }

    private func verifyFileSize(at url: URL, expectedSize: Int64) throws {
        guard let attrs = try? fileManager.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? NSNumber else {
            throw NSError(
                domain: "SDImporter.ImportEngine",
                code: 1002,
                userInfo: [NSLocalizedDescriptionKey: "無法驗證目標檔案：\(url.lastPathComponent)"]
            )
        }
        if size.int64Value != expectedSize {
            throw NSError(
                domain: "SDImporter.ImportEngine",
                code: 1003,
                userInfo: [
                    NSLocalizedDescriptionKey: "檔案大小唔一致（預期 \(expectedSize)，實際 \(size.int64Value)）：\(url.lastPathComponent)"
                ]
            )
        }
    }

    private func verifyNonEmpty(at url: URL) throws {
        guard let attrs = try? fileManager.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? NSNumber,
              size.int64Value > 0 else {
            throw NSError(
                domain: "SDImporter.ImportEngine",
                code: 1004,
                userInfo: [NSLocalizedDescriptionKey: "目標檔案為空或唔存在：\(url.lastPathComponent)"]
            )
        }
    }
}
