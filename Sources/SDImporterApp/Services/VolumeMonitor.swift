import AppKit
import Foundation

public struct DetectedVolume: Identifiable, Hashable {
    public let id: String
    public let url: URL
    public let name: String
    public let isRemovable: Bool
    public let hasCameraFolder: Bool

    public init(url: URL, name: String, isRemovable: Bool, hasCameraFolder: Bool) {
        self.id = url.path
        self.url = url
        self.name = name
        self.isRemovable = isRemovable
        self.hasCameraFolder = hasCameraFolder
    }
}

public final class VolumeMonitor: ObservableObject {
    @Published public private(set) var volumes: [DetectedVolume] = []

    public var onCameraVolumeMounted: ((DetectedVolume) -> Void)?

    private var mountObserver: NSObjectProtocol?
    private var unmountObserver: NSObjectProtocol?
    private let fileManager: FileManager

    public init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
        refreshVolumes()
        startObserving()
    }

    deinit {
        if let mountObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(mountObserver)
        }
        if let unmountObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(unmountObserver)
        }
    }

    public func refreshVolumes() {
        let keys: [URLResourceKey] = [
            .volumeNameKey,
            .volumeIsRemovableKey,
            .volumeIsEjectableKey,
            .volumeIsInternalKey,
            .volumeIsLocalKey
        ]

        let urls = fileManager.mountedVolumeURLs(
            includingResourceValuesForKeys: keys,
            options: [.skipHiddenVolumes]
        ) ?? []

        var detected: [DetectedVolume] = []
        for url in urls {
            guard url.path != "/",
                  let values = try? url.resourceValues(forKeys: Set(keys)) else {
                continue
            }

            let isLocal = values.volumeIsLocal ?? true
            let isInternal = values.volumeIsInternal ?? false
            let isRemovable = (values.volumeIsRemovable ?? false) || (values.volumeIsEjectable ?? false)
            let hasDCIM = hasCameraDirectory(at: url)

            guard isLocal && (!isInternal || isRemovable || hasDCIM) else {
                continue
            }

            let name = values.volumeName ?? url.lastPathComponent
            if name == "Time Machine Backups" || name.hasPrefix("com.apple.") {
                continue
            }

            detected.append(
                DetectedVolume(
                    url: url,
                    name: name,
                    isRemovable: isRemovable,
                    hasCameraFolder: hasDCIM
                )
            )
        }

        // Prioritize volumes that look like camera SD cards.
        volumes = detected.sorted {
            if $0.hasCameraFolder != $1.hasCameraFolder {
                return $0.hasCameraFolder && !$1.hasCameraFolder
            }
            if $0.isRemovable != $1.isRemovable {
                return $0.isRemovable && !$1.isRemovable
            }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    public func eject(volumeURL: URL) -> Result<Void, Error> {
        do {
            try NSWorkspace.shared.unmountAndEjectDevice(at: volumeURL)
            refreshVolumes()
            return .success(())
        } catch {
            return .failure(error)
        }
    }

    private func startObserving() {
        let center = NSWorkspace.shared.notificationCenter

        mountObserver = center.addObserver(
            forName: NSWorkspace.didMountNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self else { return }
            let mountedURL = notification.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL
            self.refreshVolumes()

            if let mountedURL,
               let vol = self.volumes.first(where: { $0.url.path == mountedURL.path }),
               (vol.hasCameraFolder || vol.isRemovable) {
                self.onCameraVolumeMounted?(vol)
            }
        }

        unmountObserver = center.addObserver(
            forName: NSWorkspace.didUnmountNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshVolumes()
        }
    }

    private func hasCameraDirectory(at volumeURL: URL) -> Bool {
        let candidates = [
            "DCIM",
            "PRIVATE/M4ROOT",
            "MP_ROOT",
            "AVCHD"
        ]
        return candidates.contains { relative in
            let url = volumeURL.appendingPathComponent(relative, isDirectory: true)
            var isDir: ObjCBool = false
            return fileManager.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
        }
    }
}
