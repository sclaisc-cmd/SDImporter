import AppKit
import SDImporterCore
import SwiftUI

extension AppLanguage {
    func tr(_ zh: String, _ en: String) -> String {
        switch self {
        case .traditionalChinese:
            return zh
        case .english:
            return en
        }
    }

    var next: AppLanguage {
        self == .traditionalChinese ? .english : .traditionalChinese
    }
}

extension AppAppearance {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }

    var symbolName: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max.fill"
        case .dark: return "moon.fill"
        }
    }

    func displayName(in language: AppLanguage) -> String {
        switch self {
        case .system: return language.tr("跟隨系統", "System")
        case .light: return language.tr("淺色", "Light")
        case .dark: return language.tr("深色", "Dark")
        }
    }

    var next: AppAppearance {
        switch self {
        case .system: return .light
        case .light: return .dark
        case .dark: return .system
        }
    }
}

extension DNGRetentionMode {
    func localizedName(in language: AppLanguage) -> String {
        switch self {
        case .dngOnly:
            return language.tr("只保留 .dng", "Keep .dng only")
        case .keepOriginalSubfolder:
            return language.tr("保留原 RAW 至 ./original/", "Keep RAW in ./original/")
        }
    }
}

extension DNGCompression {
    func localizedName(in language: AppLanguage) -> String {
        switch self {
        case .losslessCompressed:
            return language.tr("無損壓縮 (-c)", "Lossless (-c)")
        case .uncompressed:
            return language.tr("不壓縮 (-u)", "Uncompressed (-u)")
        }
    }
}
