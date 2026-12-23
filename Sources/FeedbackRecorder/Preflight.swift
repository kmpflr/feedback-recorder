import AVFoundation
import Foundation
import FeedbackCore

enum Preflight {
    struct Report { var microphone: Bool; var systemAudio: Bool; var assets: Bool; var recovered: [URL]; var problems: [String] }

    static func run() async -> Report {
        try? FileManager.default.createDirectory(at: Settings.sessionRoot, withIntermediateDirectories: true)
        Settings.ensureVocabularyFile()

        var report = await checkAccess()
        // Every known location: the folder can be changed while a session is recording into the old one.
        report.recovered = Settings.recordingRoots.flatMap { SessionRecovery.recoverOrphans(root: $0) }
        return report
    }

    /// Rechecks setup without touching session metadata; safe to use after launch while idle.
    static func checkAccess() async -> Report {
        var report = Report(microphone: false, systemAudio: false, assets: false, recovered: [], problems: [])
        report.microphone = await AVCaptureDevice.requestAccess(for: .audio)
        if !report.microphone { report.problems.append("Microphone access denied. Enable it in System Settings › Privacy & Security › Microphone.") }

        do { try SystemAudioCapture.probePermission(); report.systemAudio = true }
        catch { report.problems.append("System audio recording unavailable (\(error.localizedDescription)). Enable it in System Settings › Privacy & Security › System Audio Recording, or use room mode.") }

        do { try await AppleSpeechEngine.ensureAssets(localeIdentifier: Settings.localeIdentifier); report.assets = true }
        catch { report.problems.append("Speech model assets for \(Settings.localeIdentifier) could not be installed (\(error.localizedDescription)). Connect to the network and relaunch.") }

        return report
    }
}
