import AppKit
import SDImporterCore
import SwiftUI

public struct MenuBarContentView: View {
    @ObservedObject var viewModel: ImporterViewModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.colorScheme) private var systemColorScheme

    private var lang: AppLanguage { viewModel.settings.language }

    private var effectiveColorScheme: ColorScheme {
        viewModel.settings.appearance.colorScheme ?? systemColorScheme
    }

    private var isLight: Bool { effectiveColorScheme == .light }

    private var surfaceBackground: Color {
        isLight ? Color(red: 0.96, green: 0.96, blue: 0.97) : Color(red: 0.12, green: 0.12, blue: 0.13)
    }

    private var cardBackground: Color {
        isLight ? Color.white : Color(red: 0.17, green: 0.17, blue: 0.18)
    }

    private var cardBorder: Color {
        isLight ? Color.black.opacity(0.09) : Color.white.opacity(0.10)
    }

    public init(viewModel: ImporterViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerSection
            Divider()
            sourceSection
            if let plan = viewModel.currentPlan {
                summarySection(plan: plan)
                if !viewModel.allDaySummaries.isEmpty {
                    dayBreakdownSection(days: viewModel.allDaySummaries)
                }
                if !viewModel.previewRows.isEmpty {
                    previewSection
                }
            } else if viewModel.isScanning {
                HStack(spacing: 8) {
                    ProgressView().scaleEffect(0.7)
                    Text(lang.tr("正在掃描媒體同 EXIF 時間...", "Scanning media and EXIF dates..."))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(.vertical, 6)
            } else if viewModel.selectedSourceURL != nil {
                Text(lang.tr("喺所選位置搵唔到相片或影片。", "No photos or videos found in the selected location."))
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.vertical, 4)
            }
            Divider()
            destinationSection
            optionsSection
            Divider()
            footerActionSection
        }
        .padding(14)
        .frame(width: 400)
        .background(surfaceBackground)
        .environment(\.colorScheme, effectiveColorScheme)
        .preferredColorScheme(viewModel.settings.appearance.colorScheme)
        .alert(
            lang.tr("確認喺匯入後刪除 SD 卡原檔？", "Delete SD card originals after import?"),
            isPresented: $viewModel.showDeleteConfirmation
        ) {
            Button(lang.tr("取消", "Cancel"), role: .cancel) {}
            Button(lang.tr("確認匯入並刪除原檔", "Import & Delete Originals"), role: .destructive) {
                viewModel.confirmImportAndDelete()
            }
        } message: {
            Text(
                lang.tr(
                    "即將從「\(viewModel.selectedSourceName)」匯入 \(viewModel.activeImportCount) 個檔案。\n\nSD 卡上嘅檔案刪除後唔會經過廢紙簍，無法復原。\n系統只會喺複製／DNG 轉換完成並通過校驗後，先會刪除對應原檔。",
                    "About to import \(viewModel.activeImportCount) files from \"\(viewModel.selectedSourceName)\".\n\nDeleting files on an SD card bypasses Trash and cannot be undone.\nOriginals are removed only after copy/DNG conversion finishes and passes verification."
                )
            )
        }
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    private var headerSection: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Label("SDImporter", systemImage: "sdcard.fill")
                    .font(.headline)
                Text("v\(appVersion)")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Color.secondary.opacity(0.14))
                    .cornerRadius(4)
            }
            Spacer()

            Button {
                viewModel.cycleAppearance()
            } label: {
                Image(systemName: viewModel.settings.appearance.symbolName)
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.borderless)
            .help(lang.tr(
                "外觀：\(viewModel.settings.appearance.displayName(in: lang))（點擊切換）",
                "Appearance: \(viewModel.settings.appearance.displayName(in: lang)) (Click to cycle)"
            ))

            Button {
                viewModel.toggleLanguage()
            } label: {
                Text(lang.next.shortLabel)
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.secondary.opacity(0.15))
                    .cornerRadius(4)
            }
            .buttonStyle(.borderless)
            .help(lang.tr("切換為 English", "Switch to 繁體中文"))

            Button {
                openWindow(id: "settings")
                NSApp.activate(ignoringOtherApps: true)
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)
            .help(lang.tr("設定命名範本同 DNG 選項", "Settings"))

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Image(systemName: "power")
            }
            .buttonStyle(.borderless)
            .help(lang.tr("退出 SDImporter", "Quit SDImporter"))
        }
    }

    private var sourceSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(lang.tr("來源 SD 卡 / 資料夾", "Source SD Card / Folder"))
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                Button {
                    viewModel.refreshSources()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .disabled(viewModel.isImporting)
                .help(lang.tr("重新整理磁碟並掃描", "Refresh drives and rescan"))
            }

            HStack(spacing: 8) {
                Menu {
                    if viewModel.volumeMonitor.volumes.isEmpty {
                        Text(lang.tr("未偵測到外置磁碟", "No external drives detected"))
                    } else {
                        ForEach(viewModel.volumeMonitor.volumes) { vol in
                            Button {
                                viewModel.selectVolume(vol)
                            } label: {
                                Label(
                                    vol.hasCameraFolder
                                        ? lang.tr("\(vol.name) (相機卡)", "\(vol.name) (Camera Card)")
                                        : vol.name,
                                    systemImage: vol.hasCameraFolder ? "camera.fill" : "externaldrive.fill"
                                )
                            }
                        }
                    }
                } label: {
                    HStack {
                        Image(systemName: viewModel.selectedSourceIsMountedVolume ? "sdcard" : "folder")
                        Text(viewModel.selectedSourceName == "未選擇來源"
                             ? lang.tr("未選擇來源", "No Source Selected")
                             : viewModel.selectedSourceName)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(cardBackground)
                    .cornerRadius(6)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(cardBorder, lineWidth: 1)
                    )
                }
                .menuStyle(.borderlessButton)
                .disabled(viewModel.isImporting)

                Button(lang.tr("選擇...", "Choose...")) {
                    viewModel.chooseSourceFolder()
                }
                .disabled(viewModel.isImporting)
            }
        }
    }

    private func summarySection(plan: ImportPlan) -> some View {
        HStack(spacing: 6) {
            statBadge(
                title: lang.tr("待匯入", "To Import"),
                value: "\(plan.totalFilesToProcess)",
                color: isLight ? Color(red: 0.0, green: 0.42, blue: 0.88) : .accentColor
            )
            statBadge(
                title: "RAW+JPG",
                value: "\(plan.pairedShotCount)",
                color: isLight ? Color(red: 0.32, green: 0.25, blue: 0.82) : .indigo
            )
            statBadge(
                title: lang.tr("影片", "Videos"),
                value: "\(plan.videoCount)",
                color: isLight ? Color(red: 0.0, green: 0.50, blue: 0.55) : .teal
            )
            statBadge(
                title: lang.tr("跳過重複", "Duplicates"),
                value: "\(plan.duplicateCount)",
                color: isLight ? Color(red: 0.35, green: 0.35, blue: 0.38) : .secondary
            )
        }
    }

    private func statBadge(title: String, value: String, color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(.subheadline, design: .rounded).bold())
                .foregroundColor(color)
            Text(title)
                .font(.system(size: 10))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(cardBackground)
        .cornerRadius(6)
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(color.opacity(isLight ? 0.25 : 0.35), lineWidth: 1)
        )
    }

    private func dayBreakdownSection(days: [DayCountSummary]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Toggle(isOn: Binding(
                    get: { viewModel.isAllDaysSelected },
                    set: { _ in viewModel.toggleAllDays() }
                )) {
                    Text(lang.tr("匯入全部（按日期選擇）", "Import All (Select by Date)"))
                        .font(.caption)
                        .foregroundColor(.primary)
                }
                .toggleStyle(.checkbox)
                .disabled(viewModel.isImporting)

                Spacer()

                Text(lang.tr(
                    "已選 \(viewModel.selectedDayKeys.count)/\(days.count) 日",
                    "\(viewModel.selectedDayKeys.count)/\(days.count) days"
                ))
                .font(.caption2)
                .foregroundColor(.secondary)
            }

            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 2) {
                    ForEach(days) { day in
                        let isSelected = viewModel.selectedDayKeys.contains(day.dateKey)
                        Button {
                            viewModel.toggleDay(day.dateKey)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                                    .font(.system(size: 12))
                                    .foregroundColor(isSelected ? .accentColor : .secondary)

                                Text(day.dateKey)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(isSelected ? .primary : .secondary)

                                if day.videoCount > 0 {
                                    Text(lang.tr("\(day.videoCount) 影片", "\(day.videoCount) vid"))
                                        .font(.system(size: 9))
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 1)
                                        .background(Color.teal.opacity(isSelected ? 0.15 : 0.08))
                                        .foregroundColor(isSelected ? .teal : .secondary)
                                        .cornerRadius(3)
                                }

                                Spacer()

                                let photoShots = day.shotCount - day.videoCount
                                Text(lang.tr("\(photoShots) 張", "\(photoShots) shots"))
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .foregroundColor(isSelected ? .primary : .secondary)

                                Text(lang.tr("(\(day.fileCount) 檔)", "(\(day.fileCount) files)"))
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundColor(.secondary)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(viewModel.isImporting)
                    }
                }
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: min(CGFloat(days.count) * 24 + 8, 128))
            .background(cardBackground)
            .cornerRadius(6)
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(cardBorder, lineWidth: 1)
            )
        }
    }

    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(lang.tr("檔名對齊預覽", "Filename Alignment Preview"))
                .font(.caption)
                .foregroundColor(.secondary)

            VStack(alignment: .leading, spacing: 3) {
                ForEach(viewModel.previewRows) { row in
                    HStack(spacing: 6) {
                        let isSkip = row.badge == "跳過"
                        Text(isSkip ? lang.tr("跳過", "SKIP") : row.badge)
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(isSkip ? Color.secondary.opacity(0.18) : Color.accentColor.opacity(0.15))
                            .foregroundColor(isSkip ? .secondary : .accentColor)
                            .cornerRadius(3)
                        Text(row.sourceName)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                        Text("→")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        Text(row.destinationRelativePath)
                            .font(.system(size: 11, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground)
            .cornerRadius(6)
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(cardBorder, lineWidth: 1)
            )
        }
    }

    private var destinationSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(lang.tr("儲存位置", "Destination"))
                .font(.caption)
                .foregroundColor(.secondary)
            HStack {
                Text(viewModel.settings.destinationPath)
                    .font(.caption)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button(lang.tr("更改...", "Change...")) {
                    viewModel.chooseDestinationFolder()
                }
                .controlSize(.small)
                .disabled(viewModel.isImporting)
            }
        }
    }

    private var optionsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(lang.tr("RAW 轉為 DNG", "Convert RAW to DNG"), isOn: $viewModel.settings.convertToDNG)
                .disabled(viewModel.isImporting)

            if viewModel.settings.convertToDNG {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 0) {
                        ForEach(DNGRetentionMode.allCases) { mode in
                            let selected = viewModel.settings.dngRetentionMode == mode
                            Button {
                                viewModel.settings.dngRetentionMode = mode
                            } label: {
                                Text(mode.localizedName(in: lang))
                                    .font(.system(size: 11, weight: selected ? .semibold : .regular))
                                    .foregroundColor(selected ? .white : .primary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 4)
                                    .background(selected ? Color.accentColor : Color.clear)
                                    .cornerRadius(5)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(2)
                    .background(cardBackground)
                    .cornerRadius(6)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(cardBorder, lineWidth: 1)
                    )
                    .disabled(viewModel.isImporting)

                    if !viewModel.isDNGConverterAvailable {
                        Label(
                            lang.tr("未偵測到 Adobe DNG Converter，請喺設定檢查路徑。", "Adobe DNG Converter not found. Check Settings."),
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .font(.caption2)
                        .foregroundColor(.orange)
                    }
                }
                .padding(.leading, 18)
            }

            Toggle(lang.tr("分開 RAW / JPG / VIDEO 子資料夾", "Separate RAW / JPG / VIDEO subfolders"), isOn: $viewModel.settings.separateSubfolders)
                .disabled(viewModel.isImporting)
            Toggle(lang.tr("包含影片檔 (.mp4 / .mov)", "Include videos (.mp4 / .mov)"), isOn: $viewModel.settings.includeVideos)
                .disabled(viewModel.isImporting)
            Toggle(lang.tr("跳過已匯入嘅重複檔案", "Skip previously imported duplicates"), isOn: $viewModel.settings.skipDuplicates)
                .disabled(viewModel.isImporting)
            Toggle(lang.tr("完成後自動退出 (Eject) SD 卡", "Auto-eject SD card on success"), isOn: $viewModel.settings.autoEjectOnSuccess)
                .disabled(viewModel.isImporting)

            VStack(alignment: .leading, spacing: 2) {
                Toggle(isOn: $viewModel.settings.deleteSourceAfterImport) {
                    Text(lang.tr("匯入後刪除 SD 卡原檔", "Delete SD card copy after import"))
                        .foregroundColor(viewModel.settings.deleteSourceAfterImport ? .orange : .primary)
                }
                .disabled(viewModel.isImporting)

                if viewModel.settings.deleteSourceAfterImport {
                    Label(
                        lang.tr("按「開始 Import」前會彈出警告確認，校驗成功先會刪除。", "A warning dialog will confirm before deleting verified originals."),
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(.caption2)
                    .foregroundColor(.orange)
                    .padding(.leading, 18)
                }
            }
        }
        .font(.callout)
        .toggleStyle(.checkbox)
    }

    private var footerActionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if viewModel.isImporting, let progress = viewModel.progress {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: progress.fraction)
                    HStack {
                        Text("\(progress.phaseDescription): \(progress.currentFilename)")
                            .font(.caption2)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundColor(.secondary)
                        Spacer()
                        Text("\(progress.completed)/\(progress.total)")
                            .font(.caption2.monospacedDigit())
                            .foregroundColor(.secondary)
                    }
                }
            }

            if let summary = viewModel.lastSummary {
                summaryBanner(summary)
            }

            if let statusMessage = viewModel.statusMessage {
                Text(statusMessage)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            HStack {
                Button(lang.tr("打開目標資料夾", "Open Destination")) {
                    viewModel.openDestinationInFinder()
                }
                .controlSize(.regular)

                Spacer()

                if viewModel.isImporting {
                    Button(lang.tr("取消", "Cancel"), role: .cancel) {
                        viewModel.cancelImport()
                    }
                    .controlSize(.regular)
                } else {
                    Button {
                        viewModel.requestStartImport()
                    } label: {
                        Text(viewModel.activeImportCount > 0
                             ? lang.tr("開始 Import (\(viewModel.activeImportCount))", "Start Import (\(viewModel.activeImportCount))")
                             : lang.tr("開始 Import", "Start Import"))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(viewModel.settings.deleteSourceAfterImport ? .orange : .accentColor)
                    .disabled(viewModel.activeImportCount == 0 || viewModel.isScanning)
                }
            }
        }
    }

    private func summaryBanner(_ summary: ImportSummary) -> some View {
        let icon = summary.isCleanSuccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
        let color: Color = summary.isCleanSuccess ? .green : .orange
        var parts = [lang.tr("成功匯入 \(summary.importedCount)", "Imported \(summary.importedCount)")]
        if summary.convertedDNGCount > 0 { parts.append("DNG \(summary.convertedDNGCount)") }
        if summary.retainedOriginalCount > 0 { parts.append(lang.tr("保留原 RAW \(summary.retainedOriginalCount)", "Originals \(summary.retainedOriginalCount)")) }
        if summary.skippedDuplicateCount > 0 { parts.append(lang.tr("跳過重複 \(summary.skippedDuplicateCount)", "Skipped \(summary.skippedDuplicateCount)")) }
        if summary.deletedSourceCount > 0 { parts.append(lang.tr("已刪原檔 \(summary.deletedSourceCount)", "Deleted \(summary.deletedSourceCount)")) }
        if !summary.failedItems.isEmpty { parts.append(lang.tr("失敗 \(summary.failedItems.count)", "Failed \(summary.failedItems.count)")) }
        if !summary.failedDeleteItems.isEmpty { parts.append(lang.tr("刪除失敗 \(summary.failedDeleteItems.count)", "Delete failed \(summary.failedDeleteItems.count)")) }
        if summary.wasCancelled { parts.append(lang.tr("已取消", "Cancelled")) }

        return HStack(spacing: 6) {
            Image(systemName: icon)
                .foregroundColor(color)
            Text(parts.joined(separator: " · "))
                .font(.caption)
                .lineLimit(2)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.1))
        .cornerRadius(6)
    }
}
