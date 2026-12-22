import Foundation

public enum DNGRetentionMode: String, Codable, CaseIterable, Identifiable {
    case dngOnly
    case keepOriginalSubfolder

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .dngOnly:
            return "只保留 .dng"
        case .keepOriginalSubfolder:
            return "保留原 RAW 至 ./original/"
        }
    }
}

public enum DNGCompression: String, Codable, CaseIterable, Identifiable {
    case losslessCompressed
    case uncompressed

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .losslessCompressed:
            return "無損壓縮 (-c)"
        case .uncompressed:
            return "不壓縮 (-u)"
        }
    }
}

public enum AppLanguage: String, Codable, CaseIterable, Identifiable {
    case traditionalChinese = "zh-HK"
    case english = "en"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .traditionalChinese:
            return "繁體中文"
        case .english:
            return "English"
        }
    }

    public var shortLabel: String {
        switch self {
        case .traditionalChinese:
            return "中"
        case .english:
            return "EN"
        }
    }
}

public enum AppAppearance: String, Codable, CaseIterable, Identifiable {
    case system
    case light
    case dark

    public var id: String { rawValue }
}

public struct ImportSettings: Codable, Equatable {
    public static let defaultDNGConverterPath = "/Applications/Adobe DNG Converter.app/Contents/MacOS/Adobe DNG Converter"
    public static let defaultFolderTemplate = "{YYYY}-{MM}-{DD}"
    public static let defaultFilenameTemplate = "{YYYY}-{MM}-{DD}-{HH}-{mm}-{ss}-{SEQ}"

    public var destinationPath: String
    public var folderTemplate: String
    public var filenameTemplate: String
    public var convertToDNG: Bool
    public var dngRetentionMode: DNGRetentionMode
    public var dngCompression: DNGCompression
    public var dngConverterPath: String
    public var separateSubfolders: Bool
    public var includeVideos: Bool
    public var skipDuplicates: Bool
    public var autoEjectOnSuccess: Bool
    public var deleteSourceAfterImport: Bool
    public var autoOpenOnInsert: Bool
    public var language: AppLanguage
    public var appearance: AppAppearance

    public init(
        destinationPath: String = ImportSettings.defaultDestinationPath(),
        folderTemplate: String = ImportSettings.defaultFolderTemplate,
        filenameTemplate: String = ImportSettings.defaultFilenameTemplate,
        convertToDNG: Bool = false,
        dngRetentionMode: DNGRetentionMode = .dngOnly,
        dngCompression: DNGCompression = .losslessCompressed,
        dngConverterPath: String = ImportSettings.defaultDNGConverterPath,
        separateSubfolders: Bool = false,
        includeVideos: Bool = true,
        skipDuplicates: Bool = true,
        autoEjectOnSuccess: Bool = false,
        deleteSourceAfterImport: Bool = false,
        autoOpenOnInsert: Bool = true,
        language: AppLanguage = .traditionalChinese,
        appearance: AppAppearance = .system
    ) {
        self.destinationPath = destinationPath
        self.folderTemplate = folderTemplate
        self.filenameTemplate = filenameTemplate
        self.convertToDNG = convertToDNG
        self.dngRetentionMode = dngRetentionMode
        self.dngCompression = dngCompression
        self.dngConverterPath = dngConverterPath
        self.separateSubfolders = separateSubfolders
        self.includeVideos = includeVideos
        self.skipDuplicates = skipDuplicates
        self.autoEjectOnSuccess = autoEjectOnSuccess
        self.deleteSourceAfterImport = deleteSourceAfterImport
        self.autoOpenOnInsert = autoOpenOnInsert
        self.language = language
        self.appearance = appearance
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        destinationPath = try c.decodeIfPresent(String.self, forKey: .destinationPath) ?? Self.defaultDestinationPath()
        folderTemplate = try c.decodeIfPresent(String.self, forKey: .folderTemplate) ?? Self.defaultFolderTemplate
        filenameTemplate = try c.decodeIfPresent(String.self, forKey: .filenameTemplate) ?? Self.defaultFilenameTemplate
        convertToDNG = try c.decodeIfPresent(Bool.self, forKey: .convertToDNG) ?? false
        dngRetentionMode = try c.decodeIfPresent(DNGRetentionMode.self, forKey: .dngRetentionMode) ?? .dngOnly
        dngCompression = try c.decodeIfPresent(DNGCompression.self, forKey: .dngCompression) ?? .losslessCompressed
        dngConverterPath = try c.decodeIfPresent(String.self, forKey: .dngConverterPath) ?? Self.defaultDNGConverterPath
        separateSubfolders = try c.decodeIfPresent(Bool.self, forKey: .separateSubfolders) ?? false
        includeVideos = try c.decodeIfPresent(Bool.self, forKey: .includeVideos) ?? true
        skipDuplicates = try c.decodeIfPresent(Bool.self, forKey: .skipDuplicates) ?? true
        autoEjectOnSuccess = try c.decodeIfPresent(Bool.self, forKey: .autoEjectOnSuccess) ?? false
        deleteSourceAfterImport = try c.decodeIfPresent(Bool.self, forKey: .deleteSourceAfterImport) ?? false
        autoOpenOnInsert = try c.decodeIfPresent(Bool.self, forKey: .autoOpenOnInsert) ?? true
        language = try c.decodeIfPresent(AppLanguage.self, forKey: .language) ?? .traditionalChinese
        appearance = try c.decodeIfPresent(AppAppearance.self, forKey: .appearance) ?? .system
    }

    public static func defaultDestinationPath() -> String {
        let pictures = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures")
        return pictures.appendingPathComponent("SDImporter").path
    }

    public var destinationURL: URL {
        URL(fileURLWithPath: destinationPath, isDirectory: true)
    }

    private static let userDefaultsKey = "com.local.sdimporter.settings.v1"

    public static func load(from defaults: UserDefaults = .standard) -> ImportSettings {
        guard let data = defaults.data(forKey: userDefaultsKey),
              let decoded = try? JSONDecoder().decode(ImportSettings.self, from: data) else {
            return ImportSettings()
        }
        return decoded
    }

    public func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.userDefaultsKey)
        }
    }
}
