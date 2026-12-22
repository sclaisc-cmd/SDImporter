import AppKit
import Combine
import Foundation
import SDImporterCore
import SwiftUI

public struct PreviewRow: Identifiable {
    public let id: String
    public let sourceName: String
    public let destinationRelativePath: String
    public let badge: String
}

@MainActor
public final class ImporterViewModel: ObservableObject {
    @Published public var settings: ImportSettings {
        didSet {
            settings.save()
            if oldValue.appearance != settings.appearance {
                applyAppearance()
            }
            if oldValue.includeVideos != settings.includeVideos {
                scanSelectedSource()
            } else {
                rebuildPlan(preserveDaySelection: true)
            }
        }
    }

    @Published public var selectedSourceURL: URL?
    @Published public var selectedSourceIsMountedVolume: Bool = false
    @Published public private(set) var scannedShots: [MediaShot] = []
    @Published public private(set) var allDaySummaries: [DayCountSummary] = []
    @Published public var selectedDayKeys: Set<String> = []
    @Published public private(set) var currentPlan: ImportPlan?
    @Published public private(set) var previewRows: [PreviewRow] = []

    @Published public private(set) var isScanning: Bool = false
    @Published public private(set) var isImporting: Bool = false
    @Published public private(set) var progress: ImportProgress?
    @Published public private(set) var lastSummary: ImportSummary?
    @Published public private(set) var statusMessage: String?

    @Published public var showDeleteConfirmation: Bool = false
    @Published public var historyCount: Int = 0

    public let volumeMonitor: VolumeMonitor
    public var onRequestOpenPopup: (() -> Void)?

    private let scanner = MediaScanner()
    private let namingEngine = NamingEngine()
    private let duplicateDetector = DuplicateDetector()
    private let dngConverter = AdobeDNGConverter()
    private lazy var importEngine = ImportEngine(
        dngConverter: dngConverter,
        duplicateDetector: duplicateDetector
    )

    private var importTask: Task<Void, Never>?
    private var scanTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()

    public init() {
        self.settings = ImportSettings.load()
        self.volumeMonitor = VolumeMonitor()
        self.historyCount = duplicateDetector.count
        applyAppearance()

        volumeMonitor.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)

        volumeMonitor.onCameraVolumeMounted = { [weak self] volume in
            guard let self else { return }
            self.selectVolume(volume)
            if self.settings.autoOpenOnInsert {
                self.onRequestOpenPopup?()
            }
        }

        if let preferred = volumeMonitor.volumes.first(where: \.hasCameraFolder) ?? volumeMonitor.volumes.first {
            selectVolume(preferred)
        }
    }

    public func applyAppearance() {
        NSApp?.appearance = settings.appearance.nsAppearance
    }

    public func toggleLanguage() {
        settings.language = settings.language.next
    }

    public func cycleAppearance() {
        settings.appearance = settings.appearance.next
    }

    public var isDNGConverterAvailable: Bool {
        dngConverter.isAvailable(at: settings.dngConverterPath)
    }

    public var selectedSourceName: String {
        selectedSourceURL?.lastPathComponent ?? "未選擇來源"
    }

    public var activeImportCount: Int {
        currentPlan?.totalFilesToProcess ?? 0
    }

    public var isAllDaysSelected: Bool {
        !allDaySummaries.isEmpty && allDaySummaries.allSatisfy { selectedDayKeys.contains($0.dateKey) }
    }

    public func toggleAllDays() {
        if isAllDaysSelected {
            selectedDayKeys.removeAll()
        } else {
            selectedDayKeys = Set(allDaySummaries.map(\.dateKey))
        }
        rebuildPlan(preserveDaySelection: true)
    }

    public func toggleDay(_ dateKey: String) {
        if selectedDayKeys.contains(dateKey) {
            selectedDayKeys.remove(dateKey)
        } else {
            selectedDayKeys.insert(dateKey)
        }
        rebuildPlan(preserveDaySelection: true)
    }

    public func selectVolume(_ volume: DetectedVolume) {
        selectedSourceURL = volume.url
        selectedSourceIsMountedVolume = true
        lastSummary = nil
        statusMessage = nil
        scanSelectedSource()
    }

    public func chooseSourceFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "選擇來源資料夾"

        if panel.runModal() == .OK, let url = panel.url {
            selectedSourceURL = url
            selectedSourceIsMountedVolume = volumeMonitor.volumes.contains { $0.url.path == url.path }
            lastSummary = nil
            statusMessage = nil
            scanSelectedSource()
        }
    }

    public func chooseDestinationFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "選擇儲存資料夾"

        if panel.runModal() == .OK, let url = panel.url {
            settings.destinationPath = url.path
        }
    }

    public func refreshSources() {
        volumeMonitor.refreshVolumes()
        if selectedSourceURL == nil,
           let preferred = volumeMonitor.volumes.first(where: \.hasCameraFolder) ?? volumeMonitor.volumes.first {
            selectVolume(preferred)
        } else {
            scanSelectedSource()
        }
    }

    public func scanSelectedSource() {
        guard let sourceURL = selectedSourceURL else {
            scannedShots = []
            currentPlan = nil
            previewRows = []
            return
        }

        scanTask?.cancel()
        isScanning = true
        statusMessage = nil

        let includeVideos = settings.includeVideos
        let scannerRef = scanner

        scanTask = Task.detached(priority: .userInitiated) { [weak self] in
            let shots = scannerRef.scan(sourceURL: sourceURL, includeVideos: includeVideos)
            guard !Task.isCancelled else { return }
            let viewModel = self
            await MainActor.run {
                guard let viewModel else { return }
                viewModel.scannedShots = shots
                viewModel.isScanning = false
                viewModel.rebuildPlan(preserveDaySelection: false)
            }
        }
    }

    public func rebuildPlan(preserveDaySelection: Bool = true) {
        guard !scannedShots.isEmpty else {
            allDaySummaries = []
            selectedDayKeys = []
            currentPlan = nil
            previewRows = []
            return
        }

        // Compute full day breakdown first so unchecked days stay visible in the list.
        let fullPlan = namingEngine.buildPlan(
            shots: scannedShots,
            settings: settings,
            duplicateDetector: duplicateDetector
        )
        allDaySummaries = fullPlan.daySummaries
        let allKeys = Set(fullPlan.daySummaries.map(\.dateKey))

        if !preserveDaySelection {
            selectedDayKeys = allKeys
        } else {
            selectedDayKeys = selectedDayKeys.intersection(allKeys)
        }

        let plan: ImportPlan
        if selectedDayKeys.count == allKeys.count {
            plan = fullPlan
        } else if selectedDayKeys.isEmpty {
            plan = ImportPlan(
                operations: [],
                shotCount: 0,
                pairedShotCount: 0,
                videoCount: 0,
                duplicateCount: 0,
                daySummaries: fullPlan.daySummaries
            )
        } else {
            let filteredShots = scannedShots.filter { shot in
                selectedDayKeys.contains(namingEngine.dayKey(for: shot.captureDate))
            }
            plan = namingEngine.buildPlan(
                shots: filteredShots,
                settings: settings,
                duplicateDetector: duplicateDetector
            )
        }

        currentPlan = plan

        let destRoot = settings.destinationURL.path.hasSuffix("/")
            ? settings.destinationURL.path
            : settings.destinationURL.path + "/"

        previewRows = plan.operations.prefix(4).map { op in
            let relative = op.destinationURL.path.replacingOccurrences(of: destRoot, with: "")
            let badge: String
            switch op.action {
            case .copy:
                badge = "COPY"
            case .convertToDNG(let keep):
                badge = keep != nil ? "DNG+ORIG" : "DNG"
            case .skipDuplicate:
                badge = "跳過"
            }
            return PreviewRow(
                id: op.id,
                sourceName: op.source.originalFilename,
                destinationRelativePath: relative,
                badge: badge
            )
        }
    }

    public func requestStartImport() {
        guard let plan = currentPlan, plan.totalFilesToProcess > 0 else { return }
        if settings.convertToDNG && !isDNGConverterAvailable {
            statusMessage = "未搵到 Adobe DNG Converter，請先檢查設定。"
            return
        }
        if settings.deleteSourceAfterImport {
            showDeleteConfirmation = true
        } else {
            startImport()
        }
    }

    public func confirmImportAndDelete() {
        showDeleteConfirmation = false
        startImport()
    }

    public func startImport() {
        guard !isImporting, let plan = currentPlan, plan.totalFilesToProcess > 0 else { return }

        isImporting = true
        lastSummary = nil
        statusMessage = nil
        progress = ImportProgress(
            completed: 0,
            total: plan.totalFilesToProcess,
            currentFilename: "準備中...",
            phaseDescription: "準備中"
        )

        let settingsSnapshot = settings
        let engineRef = importEngine
        let shouldEject = settings.autoEjectOnSuccess && selectedSourceIsMountedVolume
        let sourceURLSnapshot = selectedSourceURL

        importTask = Task.detached(priority: .userInitiated) { [weak self] in
            let viewModel = self
            let summary = engineRef.execute(plan: plan, settings: settingsSnapshot) { progress in
                Task { @MainActor in
                    viewModel?.progress = progress
                }
            }

            await MainActor.run {
                guard let viewModel else { return }
                viewModel.isImporting = false
                viewModel.lastSummary = summary
                viewModel.historyCount = viewModel.duplicateDetector.count

                if summary.isCleanSuccess && shouldEject, let sourceURL = sourceURLSnapshot {
                    switch viewModel.volumeMonitor.eject(volumeURL: sourceURL) {
                    case .success:
                        viewModel.statusMessage = "已完成匯入並自動退出 SD 卡。"
                        viewModel.selectedSourceURL = nil
                        viewModel.scannedShots = []
                        viewModel.currentPlan = nil
                        viewModel.previewRows = []
                    case .failure(let error):
                        viewModel.statusMessage = "已完成匯入，但無法退出 SD 卡：\(error.localizedDescription)"
                    }
                } else {
                    viewModel.scanSelectedSource()
                }
            }
        }
    }

    public func cancelImport() {
        importTask?.cancel()
        importEngine.cancelActiveConversion()
    }

    public func openDestinationInFinder() {
        let url = settings.destinationURL
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.open(url)
    }

    public func clearDuplicateHistory() {
        duplicateDetector.clearHistory()
        historyCount = duplicateDetector.count
        rebuildPlan()
    }

    public func liveTemplatePreview() -> String {
        let sampleDate = Date()
        let folder = namingEngine.previewFolder(template: settings.folderTemplate, date: sampleDate)
        let name = namingEngine.previewFilename(template: settings.filenameTemplate, date: sampleDate)
        let ext = settings.convertToDNG ? "dng" : "jpg"
        return "\(folder)/\(name).\(ext)"
    }
}
