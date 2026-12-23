import AppKit
import SwiftUI
import FeedbackCore

@MainActor
final class RecordingsWindowController: NSWindowController {
    let model = RecordingsModel()
    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 520),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Recordings"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 600, height: 420)
        super.init(window: window)
        window.contentView = NSHostingView(rootView: RecordingsView(model: model))
        window.center()
    }
    required init?(coder: NSCoder) { nil }
    func present() {
        showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        refreshIfVisible()
    }
    func refreshIfVisible() {
        guard window?.isVisible == true else { return }
        Task { await model.reload() }
    }
}

@MainActor
final class RecordingsModel: ObservableObject {
    @Published var sessions: [SavedSession] = []
    @Published var query = ""
    @Published var selectedID: URL?
    @Published var loading = false
    @Published var warnings: [String] = []
    @Published var error: String?
    @Published var renaming = false
    @Published var renameText = ""
    @Published var renameError: String?
    private var generation = UUID()
    @Published var unfinishedOnly = false
    /// What was said that matches the query, per session, filled in behind the metadata matches.
    @Published private(set) var transcriptMatches: [URL: String] = [:]
    @Published private(set) var searching = false
    /// Goes up with every reload, since a transcript can have changed in a list that has not.
    @Published private(set) var revision = 0
    private var searchedQuery = ""
    var filtered: [SavedSession] {
        sessions.filter { (!unfinishedOnly || $0.needsReview) && ($0.matches(query) || transcriptMatches[$0.id] != nil) }
    }
    var selected: SavedSession? { filtered.first { $0.id == selectedID } }

    func reload() async {
        let request = UUID(); generation = request; loading = true
        let roots = Settings.recordingRoots
        let snapshot = await Task.detached(priority: .userInitiated) { SessionLibrary.load(roots: roots) }.value
        guard request == generation else { return }
        sessions = snapshot.sessions; warnings = snapshot.warnings; loading = false; revision += 1
    }
    /// Follows the query as it is typed. SwiftUI cancels the call before when the query changes.
    func searchTranscripts() async {
        let query = query.trimmingCharacters(in: .whitespaces), sessions = sessions
        if query != searchedQuery { transcriptMatches = [:]; searchedQuery = query }
        searching = query.count >= 2
        guard searching, (try? await Task.sleep(for: .milliseconds(200))) != nil else { return }
        var found: [URL: String] = [:]
        for await match in SessionLibrary.search(sessions, for: query) {
            if Task.isCancelled { return }
            found[match.session] = match.line
            transcriptMatches[match.session] = match.line
        }
        guard !Task.isCancelled else { return }
        transcriptMatches = found; searching = false
    }
    func beginRename() {
        guard let selected else { return }
        renameText = selected.name; renameError = nil; renaming = true
    }
    func saveName() {
        guard let selected else { return }
        do {
            try SessionLibrary.rename(selected.folder, to: renameText)
            renaming = false
            Task { await reload() }
        } catch { renameError = error.localizedDescription }
    }
    // MARK: naming speakers

    @Published var naming: SavedSession?
    @Published var speakers: [TranscriptSpeaker] = []
    @Published var speakerNames: [String: String] = [:]
    @Published var suggestions: [String] = []
    @Published var namingError: String?

    func beginNaming() {
        guard let selected else { return }
        guard let transcript = try? String(contentsOf: selected.folder.transcriptURL, encoding: .utf8) else {
            error = "This recording’s transcript couldn’t be read."; return
        }
        speakers = SpeakerNames.speakers(in: transcript)
        guard !speakers.isEmpty else { error = "Nobody is heard in this recording’s transcript."; return }
        speakerNames = Dictionary(uniqueKeysWithValues: speakers.map { ($0.label, $0.name ?? "") })
        suggestions = []; namingError = nil; naming = selected
    }
    func suggestNames() async {
        guard let naming else { return }
        let start = naming.state.startedAt
        do {
            let invited = try await CalendarNames.invited(from: start, to: start.addingTimeInterval(Double(naming.state.durationSeconds)))
            // Asking for access can take long enough to move on to another recording.
            guard self.naming?.id == naming.id else { return }
            suggestions = invited; namingError = nil
        } catch {
            guard self.naming?.id == naming.id else { return }
            namingError = error.localizedDescription
        }
    }
    func saveSpeakerNames() {
        guard let session = naming else { return }
        do {
            try SessionLibrary.nameSpeakers(session.folder, speakerNames)
            Task { await reload() }
            let before = Dictionary(uniqueKeysWithValues: speakers.map { ($0.label, $0.name) })
            let changed = speakerNames.filter { SpeakerNames.clean($0.value) != before[$0.key] ?? nil }
            let kept = speakerNames.filter { changed[$0.key] == nil }
            Task {
                do { try await VoiceMemoryStore.shared.learn(changed, confirming: kept, in: session.folder) }
                catch { self.error = "The names were saved, but the voices could not be remembered: \(error.localizedDescription)" }
            }
            naming = nil
        }
        catch { namingError = error.localizedDescription }
    }

    func openSelected() {
        guard let selected else { return }
        if !NSWorkspace.shared.open(selected.folder.url) { error = "This session folder couldn’t be opened. Refresh the list and check that its disk is connected." }
    }
    func copySelectedCommand(_ skill: SessionSkill) {
        guard let selected else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(selected.folder.command(skill, for: Settings.feedbackAgent), forType: .string)
        Notifier.post(title: "Copied \(skill.displayName) command", body: selected.name)
    }
}

struct RecordingsView: View {
    private struct SearchKey: Equatable { var query: String; var revision: Int }
    @ObservedObject var model: RecordingsModel
    @AppStorage(Settings.Key.sessionRoot, store: Settings.defaults) private var sessionPath = Settings.defaultSessionRoot.path

    private var emptyTitle: String {
        if !model.query.isEmpty { return "No matching recordings" }
        return model.sessions.isEmpty ? "No recordings yet" : "Nothing left to review"
    }
    private var emptyHint: String {
        if !model.query.isEmpty { return "Try a different word, name, date or microphone." }
        return model.sessions.isEmpty ? "Start a session from the menu bar to see it here." : "Turn off Unfinished only to see every recording."
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Your recordings").font(.title2.weight(.semibold))
                    Text("Sessions from your saved recording locations.").foregroundStyle(.secondary)
                }
                Spacer()
                Button { Task { await model.reload() } } label: { Image(systemName: "arrow.clockwise") }
                    .help("Refresh recordings").accessibilityLabel("Refresh recordings")
                    .disabled(model.loading)
            }.padding(20)
            HStack(spacing: 12) {
                TextField("Search what was said, names, dates or microphones", text: $model.query)
                    .textFieldStyle(.roundedBorder)
                Toggle("Unfinished only", isOn: $model.unfinishedOnly)
                    .help("Hide recordings whose feedback items are all done.")
            }.padding(.horizontal, 20).padding(.bottom, 12)
            .task(id: SearchKey(query: model.query, revision: model.revision)) { await model.searchTranscripts() }
            if model.loading && model.sessions.isEmpty {
                Spacer(); ProgressView("Loading recordings…"); Spacer()
            } else if model.filtered.isEmpty && model.searching {
                Spacer(); ProgressView("Searching transcripts…"); Spacer()
            } else if model.filtered.isEmpty {
                Spacer()
                Image(systemName: "waveform").font(.largeTitle).foregroundStyle(.secondary)
                Text(emptyTitle).font(.headline).padding(.top, 8)
                Text(emptyHint)
                    .foregroundStyle(.secondary).padding(.top, 2)
                Spacer()
            } else {
                List(selection: $model.selectedID) {
                    ForEach(model.filtered) { session in
                        HStack(spacing: 12) {
                            Image(systemName: session.state.mode == .call ? "person.2.wave.2" : "mic")
                                .foregroundStyle(.blue).frame(width: 24)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(session.name).fontWeight(.medium).lineLimit(1)
                                Text(session.state.startedAt.formatted(date: .abbreviated, time: .shortened)
                                     + " · " + Timestamp.format(Double(session.state.durationSeconds))
                                     + " · \(session.state.counts.shots) images")
                                    .font(.callout).foregroundStyle(.secondary)
                                if let line = model.transcriptMatches[session.id] {
                                    Text(line).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                                }
                            }
                            Spacer()
                            if session.state.state == .recording {
                                Text("In progress").font(.caption).foregroundStyle(.secondary)
                            } else if session.state.stopReason == .error || session.state.stopReason == .crash {
                                Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                                    .help("This session ended with an error or interruption; its output may be incomplete.")
                            }
                            if session.state.state != .recording {
                                Text(session.reviewSummary)
                                    .font(.caption).foregroundStyle(session.needsReview ? .primary : .secondary)
                                    .help(session.progress != nil ? "From the feedback-items.md in this recording’s folder."
                                        : session.hasNotes ? "This recording has a meeting-notes.md."
                                        : "Neither skill has been run on this recording.")
                            }
                        }
                        .padding(.vertical, 5).tag(session.id)
                        .help((session.folder.url.path as NSString).abbreviatingWithTildeInPath)
                    }
                }.listStyle(.inset)
            }
            if !model.warnings.isEmpty {
                Text(model.warnings.joined(separator: "\n"))
                    .font(.caption).foregroundStyle(.orange).lineLimit(3)
                    .textSelection(.enabled).padding(.horizontal, 20).padding(.vertical, 8)
            }
            Divider()
            HStack {
                Button("Open Folder", action: model.openSelected)
                Menu("Copy Command") {
                    ForEach(SessionSkill.allCases, id: \.self) { skill in
                        Button("Copy \(skill.displayName) command") { model.copySelectedCommand(skill) }
                    }
                } primaryAction: { model.copySelectedCommand(.feedback) }.fixedSize()
                Spacer()
                Button("Name Speakers…", action: model.beginNaming)
                    .disabled(model.selected?.state.state != .stopped)
                Button("Rename…", action: model.beginRename)
            }.disabled(model.selected == nil).padding(16)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .task(id: sessionPath) { await model.reload() }
        .sheet(item: $model.naming) { _ in NameSpeakersView(model: model) }
        .sheet(isPresented: $model.renaming) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Name this recording").font(.headline)
                TextField("Session name", text: $model.renameText).textFieldStyle(.roundedBorder).onSubmit(model.saveName)
                Text("Only the display name changes. The session’s files and feedback command keep the same path.")
                    .font(.callout).foregroundStyle(.secondary)
                if let message = model.renameError { Text(message).foregroundStyle(.red).font(.callout) }
                HStack {
                    Spacer()
                    Button("Cancel") { model.renaming = false }.keyboardShortcut(.cancelAction)
                    Button("Save", action: model.saveName).keyboardShortcut(.defaultAction)
                        .disabled(model.renameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }.padding(24).frame(width: 400)
        }
        .alert("There’s a problem with this recording", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("OK") { model.error = nil }
        } message: { Text(model.error ?? "") }
    }
}

/// One row per voice with something they said, to put a name to.
private struct NameSpeakersView: View {
    @ObservedObject var model: RecordingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Name the speakers").font(.headline)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(model.speakers) { speaker in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(speaker.label).fontWeight(.medium).frame(width: 64, alignment: .leading)
                                TextField("Name", text: binding(speaker.label)).textFieldStyle(.roundedBorder)
                                    .accessibilityLabel("Name for \(speaker.label)")
                                if !model.suggestions.isEmpty {
                                    Menu("Suggestions") {
                                        ForEach(model.suggestions, id: \.self) { name in
                                            Button(name) { model.speakerNames[speaker.label] = name }
                                        }
                                    }.fixedSize()
                                }
                            }
                            Text("“\(speaker.quote)”").font(.callout).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                }.padding(.trailing, 8).padding(.vertical, 2)
            }.frame(maxHeight: 320)
            Text("Names are written into the transcript next to the label, such as Dana (Them 2). Leave one blank to keep the plain label.")
                .font(.callout).foregroundStyle(.secondary)
            if let message = model.namingError { Text(message).foregroundStyle(.red).font(.callout) }
            HStack {
                Button("Suggest from Calendar") { Task { await model.suggestNames() } }
                Spacer()
                Button("Cancel") { model.naming = nil }.keyboardShortcut(.cancelAction)
                Button("Save", action: model.saveSpeakerNames).keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 520)
    }

    private func binding(_ label: String) -> Binding<String> {
        Binding(get: { model.speakerNames[label] ?? "" }, set: { model.speakerNames[label] = $0 })
    }
}
