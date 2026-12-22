import Foundation

public enum FileAction: Equatable {
    case copy
    case convertToDNG(keepOriginalAt: URL?)
    case skipDuplicate
}

public struct PlannedFileOperation: Identifiable, Equatable {
    public let id: String
    public let shotID: String
    public let source: MediaItem
    public let destinationURL: URL
    public let action: FileAction

    public var willWriteFile: Bool {
        if case .skipDuplicate = action { return false }
        return true
    }

    public init(
        shotID: String,
        source: MediaItem,
        destinationURL: URL,
        action: FileAction
    ) {
        self.id = source.url.path
        self.shotID = shotID
        self.source = source
        self.destinationURL = destinationURL
        self.action = action
    }
}

public struct DayCountSummary: Identifiable, Equatable {
    public var id: String { dateKey }
    public let dateKey: String
    public let shotCount: Int
    public let pairedCount: Int
    public let videoCount: Int
    public let fileCount: Int

    public init(dateKey: String, shotCount: Int, pairedCount: Int, videoCount: Int, fileCount: Int) {
        self.dateKey = dateKey
        self.shotCount = shotCount
        self.pairedCount = pairedCount
        self.videoCount = videoCount
        self.fileCount = fileCount
    }
}

public struct ImportPlan: Equatable {
    public let operations: [PlannedFileOperation]
    public let shotCount: Int
    public let pairedShotCount: Int
    public let videoCount: Int
    public let duplicateCount: Int
    public let daySummaries: [DayCountSummary]

    public var activeOperations: [PlannedFileOperation] {
        operations.filter(\.willWriteFile)
    }

    public var totalFilesToProcess: Int {
        activeOperations.count
    }

    public init(
        operations: [PlannedFileOperation],
        shotCount: Int,
        pairedShotCount: Int,
        videoCount: Int,
        duplicateCount: Int,
        daySummaries: [DayCountSummary] = []
    ) {
        self.operations = operations
        self.shotCount = shotCount
        self.pairedShotCount = pairedShotCount
        self.videoCount = videoCount
        self.duplicateCount = duplicateCount
        self.daySummaries = daySummaries
    }
}

public struct ImportProgress: Equatable {
    public let completed: Int
    public let total: Int
    public let currentFilename: String
    public let phaseDescription: String

    public var fraction: Double {
        guard total > 0 else { return 0 }
        return Double(completed) / Double(total)
    }

    public init(completed: Int, total: Int, currentFilename: String, phaseDescription: String) {
        self.completed = completed
        self.total = total
        self.currentFilename = currentFilename
        self.phaseDescription = phaseDescription
    }
}

public struct ImportErrorItem: Identifiable, Equatable {
    public let id: String
    public let filename: String
    public let message: String

    public init(filename: String, message: String) {
        self.id = "\(filename)|\(message)"
        self.filename = filename
        self.message = message
    }
}

public struct ImportSummary: Equatable {
    public var importedCount: Int
    public var convertedDNGCount: Int
    public var retainedOriginalCount: Int
    public var skippedDuplicateCount: Int
    public var deletedSourceCount: Int
    public var failedItems: [ImportErrorItem]
    public var failedDeleteItems: [ImportErrorItem]
    public var wasCancelled: Bool

    public var isCleanSuccess: Bool {
        !wasCancelled && failedItems.isEmpty && failedDeleteItems.isEmpty
    }

    public init(
        importedCount: Int = 0,
        convertedDNGCount: Int = 0,
        retainedOriginalCount: Int = 0,
        skippedDuplicateCount: Int = 0,
        deletedSourceCount: Int = 0,
        failedItems: [ImportErrorItem] = [],
        failedDeleteItems: [ImportErrorItem] = [],
        wasCancelled: Bool = false
    ) {
        self.importedCount = importedCount
        self.convertedDNGCount = convertedDNGCount
        self.retainedOriginalCount = retainedOriginalCount
        self.skippedDuplicateCount = skippedDuplicateCount
        self.deletedSourceCount = deletedSourceCount
        self.failedItems = failedItems
        self.failedDeleteItems = failedDeleteItems
        self.wasCancelled = wasCancelled
    }
}
