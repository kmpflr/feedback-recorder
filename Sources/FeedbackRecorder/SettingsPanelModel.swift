import AppKit
import AVFoundation
import SwiftUI
import UserNotifications
import FeedbackCore

@MainActor
final class SettingsPanelModel: ObservableObject {
    @Published var hotkeyLabel: String
    @Published var shortcutError: String?
    @Published var accessReport: Preflight.Report?
    @Published var recordingActive: Bool
    @Published var checkingAccess = false
    @Published var accessError: String?
    @Published var microphoneStatus = "Not checked"
    @Published var notificationStatus = "Not checked"
    enum SpeakerModel: Equatable { case unknown, missing, preparing, ready, failed(String) }
    @Published var speakerModel = SpeakerModel.unknown
    let onMetersChanged: () -> Void
    let onCaptureShortcut: (Bool) -> Void
    private let changeShortcut: (RecordingShortcut, String?) throws -> String
    private let checkAccess: () async throws -> Preflight.Report

    init(hotkeyLabel: String, accessReport: Preflight.Report?, recordingActive: Bool,
         onMetersChanged: @escaping () -> Void,
         onCaptureShortcut: @escaping (Bool) -> Void,
         onShortcutChange: @escaping (RecordingShortcut, String?) throws -> String,
         onCheckAccess: @escaping () async throws -> Preflight.Report) {
        self.hotkeyLabel = hotkeyLabel; self.accessReport = accessReport; self.recordingActive = recordingActive
        self.onMetersChanged = onMetersChanged; self.onCaptureShortcut = onCaptureShortcut
        self.changeShortcut = onShortcutChange; self.checkAccess = onCheckAccess
    }

    func updateShortcut(_ shortcut: RecordingShortcut, displayKey: String?) throws {
        hotkeyLabel = try changeShortcut(shortcut, displayKey)
        shortcutError = nil
    }

    func restoreShortcut() {
        do { try updateShortcut(RecordingShortcut(keyCode: 15, modifiers: (1 << 8) | (1 << 11) | (1 << 12)), displayKey: "R") }
        catch { shortcutError = error.localizedDescription }
    }

    /// Fetches the speaker model when detection is turned on, so the first recording does not wait
    /// for the download and a failure shows up here rather than in a transcript.
    func prepareSpeakerModel() async {
        guard speakerModel != .preparing, speakerModel != .ready else { return }
        speakerModel = .preparing
        do { try await FluidSpeakerDetector.prepare(); speakerModel = .ready }
        catch { speakerModel = .failed(error.localizedDescription) }
    }

    /// Says so when a download never finished, which is otherwise forgotten once the app quits.
    func checkSpeakerModel() {
        guard speakerModel == .unknown || speakerModel == .missing else { return }
        speakerModel = FluidSpeakerDetector.isDownloaded ? .unknown : .missing
    }

    @Published var rememberedVoices: [String] = []
    @Published var voicesError: String?
    func refreshVoices() async { rememberedVoices = await VoiceMemoryStore.shared.known() }
    func forgetVoice(_ name: String?) async {
        do {
            if let name { try await VoiceMemoryStore.shared.forget(name) } else { try await VoiceMemoryStore.shared.forgetEverything() }
            voicesError = nil
        } catch { voicesError = "The stored voices could not be deleted: \(error.localizedDescription)" }
        await refreshVoices()
    }

    func refreshPassiveStatus() async {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: microphoneStatus = "Allowed"
        case .denied: microphoneStatus = "Denied"
        case .restricted: microphoneStatus = "Restricted"
        case .notDetermined: microphoneStatus = "Not requested"
        @unknown default: microphoneStatus = "Unknown"
        }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: notificationStatus = "Allowed"
        case .denied: notificationStatus = "Off (optional)"
        case .notDetermined: notificationStatus = "Not requested (optional)"
        @unknown default: notificationStatus = "Unknown"
        }
    }

    func recheckAccess() async {
        guard !checkingAccess, !recordingActive else { return }
        checkingAccess = true; accessError = nil
        defer { checkingAccess = false }
        do { accessReport = try await checkAccess() }
        catch { accessError = error.localizedDescription }
        await refreshPassiveStatus()
    }
}
