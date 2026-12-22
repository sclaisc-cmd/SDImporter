import Foundation

public final class ImportEngine {
    public static let defaultDNGBatchSize = 50

    private let fileManager: FileManager
    private let dngConverter: DNGConverting
    private let duplicateDetector: DuplicateDetector
    private let dngBatchSize: Int

    public init(
        fileManager: FileManager = .default,
        dngConverter: DNGConverting = AdobeDNGConverter(),
        duplicateDetector: DuplicateDetector = DuplicateDetector(),
        dngBatchSize: Int = ImportEngine.defaultDNGBatchSize
    ) {
        self.fileManager = fileManager
        self.dngConverter = dngConverter
        self.duplicateDetector = duplicateDetector
        self.dngBatchSize = max(1, dngBatchSize)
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
        var completedCount = 0
        var newlyImportedFingerprints: [String] = []
        var verifiedSourcesToDelete: [MediaItem] = []

        var copyOps: [PlannedFileOperation] = []
        var dngOps: [PlannedFileOperation] = []

        for op in activeOps {
            switch op.action {
            case .copy:
                copyOps.append(op)
            case .convertToDNG:
                dngOps.append(op)
            case .skipDuplicate:
                break
            }
        }

        // Phase 1: Copy JPG / Video / already-DNG files
        for op in copyOps {
            if Task.isCancelled {
                summary.wasCancelled = true
                break
            }

            let source = op.source
            onProgress(
                ImportProgress(
                    completed: completedCount,
                    total: total,
                    currentFilename: "\(source.originalFilename) → \(op.destinationURL.lastPathComponent)",
                    phaseDescription: "複製中"
                )
            )

            do {
                try copyAndVerify(from: source.url, to: op.destinationURL, expectedSize: source.fileSize)
                summary.importedCount += 1
                newlyImportedFingerprints.append(source.fingerprint)
                verifiedSourcesToDelete.append(source)
            } catch {
                summary.failedItems.append(
                    ImportErrorItem(
                        filename: source.originalFilename,
                        message: error.localizedDescription
                    )
                )
            }
            completedCount += 1
        }

        // Phase 2: Batch-convert RAW files with Adobe DNG Converter (single process launch per batch)
        if !summary.wasCancelled && !dngOps.isEmpty {
            let batches = makeDNGBatches(from: dngOps, maxSize: dngBatchSize)

            for (batchIndex, batch) in batches.enumerated() {
                if Task.isCancelled {
                    summary.wasCancelled = true
                    break
                }

                let tempDir = fileManager.temporaryDirectory
                    .appendingPathComponent("SDImporter-DNG-\(UUID().uuidString)", isDirectory: true)
                defer { try? fileManager.removeItem(at: tempDir) }

                onProgress(
                    ImportProgress(
                        completed: completedCount,
                        total: total,
                        currentFilename: "批次 \(batchIndex + 1)/\(batches.count)（\(batch.count) 張 RAW）",
                        phaseDescription: "批量轉 DNG 中"
                    )
                )

                do {
                    try dngConverter.convertBatch(
                        sourceURLs: batch.map(\.source.url),
                        outputDirectory: tempDir,
                        converterPath: settings.dngConverterPath,
                        compression: settings.dngCompression
                    )
                } catch DNGConverterError.cancelled {
                    summary.wasCancelled = true
                    break
                } catch {
                    for op in batch {
                        summary.failedItems.append(
                            ImportErrorItem(
                                filename: op.source.originalFilename,
                                message: error.localizedDescription
                            )
                        )
                        completedCount += 1
                    }
                    continue
                }

                // Map each temp <stem>.dng back to its aligned destination path and verify
                let tempFiles = (try? fileManager.contentsOfDirectory(
                    at: tempDir,
                    includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles]
                )) ?? []
                var lookup: [String: URL] = [:]
                for url in tempFiles {
                    if url.pathExtension.lowercased() == "dng" {
                        lookup[url.deletingPathExtension().lastPathComponent.lowercased()] = url
                    }
                }

                for op in batch {
                    if Task.isCancelled {
                        summary.wasCancelled = true
                        break
                    }

                    let source = op.source
                    onProgress(
                        ImportProgress(
                            completed: completedCount,
                            total: total,
                            currentFilename: "\(source.originalFilename) → \(op.destinationURL.lastPathComponent)",
                            phaseDescription: "整理並校驗 DNG"
                        )
                    )

                    do {
                        guard let convertedURL = lookup[source.originalStem.lowercased()] else {
                            throw DNGConverterError.outputMissing(op.destinationURL)
                        }

                        if case .convertToDNG(let keepOriginalURL) = op.action {
                            try moveOrCopyFile(from: convertedURL, to: op.destinationURL)
                            try verifyNonEmpty(at: op.destinationURL)

                            if let backupURL = keepOriginalURL {
                                try copyAndVerify(from: source.url, to: backupURL, expectedSize: source.fileSize)
                                summary.retainedOriginalCount += 1
                            }

                            summary.convertedDNGCount += 1
                            summary.importedCount += 1
                            newlyImportedFingerprints.append(source.fingerprint)
                            verifiedSourcesToDelete.append(source)
                        }
                    } catch {
                        summary.failedItems.append(
                            ImportErrorItem(
                                filename: source.originalFilename,
                                message: error.localizedDescription
                            )
                        )
                    }
                    completedCount += 1
                }
            }
        }

        if !newlyImportedFingerprints.isEmpty {
            duplicateDetector.markImportedBatch(newlyImportedFingerprints)
        }

        // Phase 3: Delete source files ONLY after copy/conversion + verification succeeded and task was not cancelled.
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

    /// Groups DNG operations into batches with unique lowercase stems so temp `<stem>.dng` outputs never collide.
    private func makeDNGBatches(from operations: [PlannedFileOperation], maxSize: Int) -> [[PlannedFileOperation]] {
        var batches: [[PlannedFileOperation]] = []
        var currentBatch: [PlannedFileOperation] = []
        var usedStems: Set<String> = []

        for op in operations {
            let lowerStem = op.source.originalStem.lowercased()
            if currentBatch.count >= maxSize || usedStems.contains(lowerStem) {
                if !currentBatch.isEmpty {
                    batches.append(currentBatch)
                }
                currentBatch = []
                usedStems.removeAll()
            }
            currentBatch.append(op)
            usedStems.insert(lowerStem)
        }

        if !currentBatch.isEmpty {
            batches.append(currentBatch)
        }
        return batches
    }

    private func moveOrCopyFile(from sourceURL: URL, to destinationURL: URL) throws {
        let dir = destinationURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        if fileManager.fileExists(atPath: destinationURL.path) {
            throw NSError(
                domain: "SDImporter.ImportEngine",
                code: 1001,
                userInfo: [NSLocalizedDescriptionKey: "目標檔案已存在：\(destinationURL.lastPathComponent)"]
            )
        }
        do {
            try fileManager.moveItem(at: sourceURL, to: destinationURL)
        } catch {
            // Fallback to copy if moving across different volumes fails
            try fileManager.copyItem(at: sourceURL, to: destinationURL)
        }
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
