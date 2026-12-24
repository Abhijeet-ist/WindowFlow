import Foundation

/// Loads and persists `WindowFlowSettings` as a single versioned JSON file.
/// `@unchecked Sendable`: `fileURL` is immutable and encoders/decoders are created per call;
/// only the immutable `FileManager` reference prevents compiler-verified `Sendable` conformance.
public final class SettingsStore: @unchecked Sendable {
    public let fileURL: URL
    private let fileManager: FileManager

    public init(fileURL: URL = SettingsStore.defaultFileURL(), fileManager: FileManager = .default) {
        self.fileURL = fileURL
        self.fileManager = fileManager
    }

    private func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    public static func defaultFileURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return base
            .appendingPathComponent("WindowFlow", isDirectory: true)
            .appendingPathComponent("settings.json")
    }

    public func load() -> WindowFlowSettings {
        guard fileManager.fileExists(atPath: fileURL.path) else {
            return WindowFlowSettings()
        }
        do {
            let data = try Data(contentsOf: fileURL)
            var settings = try makeDecoder().decode(WindowFlowSettings.self, from: data)
            if settings.schemaVersion < WindowFlowSettings.currentSchemaVersion {
                settings.schemaVersion = WindowFlowSettings.currentSchemaVersion
                try? save(settings)
            }
            return settings
        } catch {
            return WindowFlowSettings()
        }
    }

    public func save(_ settings: WindowFlowSettings) throws {
        var toSave = settings
        toSave.schemaVersion = WindowFlowSettings.currentSchemaVersion
        let dir = fileURL.deletingLastPathComponent()
        if !fileManager.fileExists(atPath: dir.path) {
            try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        let data = try makeEncoder().encode(toSave)
        try data.write(to: fileURL, options: .atomic)
    }

    public func exportJSON(_ settings: WindowFlowSettings) throws -> Data {
        try makeEncoder().encode(settings)
    }

    public func importJSON(_ data: Data) throws -> WindowFlowSettings {
        var settings = try makeDecoder().decode(WindowFlowSettings.self, from: data)
        settings.schemaVersion = WindowFlowSettings.currentSchemaVersion
        return settings
    }
}
