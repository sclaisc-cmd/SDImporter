import SDImporterCore
import SwiftUI

public struct SettingsView: View {
    @ObservedObject var viewModel: ImporterViewModel

    private var lang: AppLanguage { viewModel.settings.language }
    private let tokens = ["{YYYY}", "{MM}", "{DD}", "{HH}", "{mm}", "{ss}", "{SEQ}", "{ORIG}", "{CAMERA}"]

    public init(viewModel: ImporterViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        Form {
            Section(lang.tr("外觀與語言", "Appearance & Language")) {
                Picker(lang.tr("語言", "Language"), selection: $viewModel.settings.language) {
                    ForEach(AppLanguage.allCases) { option in
                        Text(option.displayName).tag(option)
                    }
                }
                .pickerStyle(.segmented)

                Picker(lang.tr("外觀模式", "Appearance"), selection: $viewModel.settings.appearance) {
                    ForEach(AppAppearance.allCases) { mode in
                        Text(mode.displayName(in: lang)).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section(lang.tr("命名範本（同秒連拍會自動由 0001 遞增，跨秒重設）", "Naming Templates (sequence increments per second)")) {
                VStack(alignment: .leading, spacing: 6) {
                    TextField(lang.tr("資料夾範本", "Folder Template"), text: $viewModel.settings.folderTemplate)
                        .font(.system(.body, design: .monospaced))
                    TextField(lang.tr("檔名範本", "Filename Template"), text: $viewModel.settings.filenameTemplate)
                        .font(.system(.body, design: .monospaced))

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(tokens, id: \.self) { token in
                                Button(token) {
                                    viewModel.settings.filenameTemplate += token
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                .font(.system(.caption2, design: .monospaced))
                            }
                        }
                    }

                    HStack {
                        Text(lang.tr("預覽：", "Preview:"))
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Text(viewModel.liveTemplatePreview())
                            .font(.system(.caption, design: .monospaced))
                            .foregroundColor(.accentColor)
                        Spacer()
                        Button(lang.tr("重設預設", "Reset")) {
                            viewModel.settings.folderTemplate = ImportSettings.defaultFolderTemplate
                            viewModel.settings.filenameTemplate = ImportSettings.defaultFilenameTemplate
                        }
                        .controlSize(.mini)
                    }
                }
            }

            Section("Adobe DNG Converter") {
                HStack {
                    TextField(lang.tr("執行檔路徑", "Executable Path"), text: $viewModel.settings.dngConverterPath)
                        .font(.system(.caption, design: .monospaced))
                    Circle()
                        .fill(viewModel.isDNGConverterAvailable ? Color.green : Color.red)
                        .frame(width: 9, height: 9)
                        .help(viewModel.isDNGConverterAvailable
                              ? lang.tr("已找到 Adobe DNG Converter", "Adobe DNG Converter found")
                              : lang.tr("未找到執行檔", "Executable not found"))
                }

                Picker(lang.tr("壓縮模式", "Compression"), selection: $viewModel.settings.dngCompression) {
                    ForEach(DNGCompression.allCases) { mode in
                        Text(mode.localizedName(in: lang)).tag(mode)
                    }
                }

                Picker(lang.tr("保留策略", "Retention"), selection: $viewModel.settings.dngRetentionMode) {
                    ForEach(DNGRetentionMode.allCases) { mode in
                        Text(mode.localizedName(in: lang)).tag(mode)
                    }
                }
            }

            Section(lang.tr("自動化與紀錄", "Automation & History")) {
                Toggle(lang.tr("插入 SD 卡時自動彈出匯入視窗", "Open import window when an SD card is inserted"), isOn: $viewModel.settings.autoOpenOnInsert)

                HStack {
                    Text(lang.tr("已記錄去重檔案數：\(viewModel.historyCount)", "Recorded duplicate fingerprints: \(viewModel.historyCount)"))
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                    Button(lang.tr("清除去重紀錄", "Clear History"), role: .destructive) {
                        viewModel.clearDuplicateHistory()
                    }
                    .controlSize(.small)
                    .disabled(viewModel.historyCount == 0)
                }
            }

            Section {
                HStack {
                    Text("SDImporter")
                        .font(.caption.bold())
                    Spacer()
                    let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
                    let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
                    Text("v\(version) (\(build))")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundColor(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 480)
        .preferredColorScheme(viewModel.settings.appearance.colorScheme)
    }
}
