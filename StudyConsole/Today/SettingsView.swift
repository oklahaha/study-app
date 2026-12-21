import SwiftUI
import UniformTypeIdentifiers

/// App settings: appearance, daily reminder, and offline JSON backup/restore.
struct SettingsView: View {
    @Environment(AppStore.self) private var app
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    @State private var denied = false
    @State private var exportDocument: BackupDocument?
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var pendingImport: BackupBundle?
    @State private var statusMessage: String?
    @State private var unreadableModes: [String]?

    var body: some View {
        NavigationStack {
            Form {
                Section("Appearance") {
                    Picker("Appearance", selection: Binding(get: { app.settings.colorScheme },
                                                            set: { app.setAppearance($0) })) {
                        Text("System").tag(ColorScheme?.none)
                        Text("Light").tag(ColorScheme?.some(.light))
                        Text("Dark").tag(ColorScheme?.some(.dark))
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                Section {
                    Toggle("Daily reminder", isOn: Binding(get: { app.settings.reminderOn }, set: { on in
                        Task { await setReminder(on) }
                    }))
                    if app.settings.reminderOn {
                        DatePicker("Time", selection: time, displayedComponents: .hourAndMinute)
                    }
                } footer: {
                    Text("A notification each day saying how many flashcards are waiting. None on a day with nothing to study.")
                }

                if denied {
                    Section {
                        Text("Notifications are off for Study Console. Allow them in Settings.")
                        Button("Open Settings") {
                            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                        }
                    }
                }

                Section {
                    Button("Export progress backup", systemImage: "square.and.arrow.up") {
                        export(omittingUnreadable: false)
                    }
                    Button("Restore from backup", systemImage: "square.and.arrow.down") {
                        showImporter = true
                    }
                } header: {
                    Text("Backup")
                } footer: {
                    Text("Save or restore quiz progress, flashcard schedules, streaks, bookmarks, mock history and unfinished exams as a local JSON file. Running timers keep counting down.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .presentationDetents([.medium, .large])
            .task { await refreshPermissionState() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    Task { await refreshPermissionState(rescheduleIfNowAllowed: true) }
                }
            }
            .fileExporter(isPresented: $showExporter, document: exportDocument, contentType: .json,
                          defaultFilename: BackupCodec.defaultFilename()) { result in
                switch result {
                case .success:
                    statusMessage = "Backup exported."
                case .failure(let error):
                    statusMessage = "Export failed: \(error.localizedDescription)"
                }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
                handleImport(result)
            }
            .confirmationDialog("Export without \((unreadableModes ?? []).formatted(.list(type: .and)))?",
                                isPresented: Binding(get: { unreadableModes != nil }, set: { if !$0 { unreadableModes = nil } }),
                                titleVisibility: .visible) {
                Button("Export without it") { export(omittingUnreadable: true) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Their saved progress couldn't be read, so the backup will leave them out, and restoring the backup won't change them.")
            }
            .confirmationDialog("Restore progress from this backup?",
                                isPresented: Binding(get: { pendingImport != nil }, set: { if !$0 { pendingImport = nil } }),
                                titleVisibility: .visible) {
                Button("Restore and replace current progress", role: .destructive) {
                    if let bundle = pendingImport {
                        pendingImport = nil
                        do {
                            try library.restoreBackup(bundle)
                            statusMessage = "Progress restored from backup."
                            // The backup's reminder setting needs this device's permission too.
                            if app.settings.reminderOn { Task { await setReminder(true) } }
                        } catch {
                            statusMessage = error as? BackupError == .restoreInterrupted
                                ? error.localizedDescription : "Nothing was restored: \(error.localizedDescription)"
                        }
                    }
                }
                Button("Cancel", role: .cancel) { pendingImport = nil }
            } message: {
                if let date = pendingImport?.exportedAt {
                    Text("Exported \(date.formatted(date: .abbreviated, time: .shortened)). Current progress for included modes will be replaced.")
                }
            }
            .alert("Backup", isPresented: Binding(get: { statusMessage != nil }, set: { if !$0 { statusMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(statusMessage ?? "")
            }
        }
    }

    private var time: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: app.settings.reminderHour, minute: app.settings.reminderMinute,
                                  second: 0, of: .now) ?? .now
        } set: { date in
            let c = Calendar.current.dateComponents([.hour, .minute], from: date)
            app.setReminder(on: true, hour: c.hour ?? 19, minute: c.minute ?? 0)
            library.rescheduleReminders()
        }
    }

    /// Re-checks notification status, including after returning from the iOS Settings app.
    private func refreshPermissionState(rescheduleIfNowAllowed: Bool = false) async {
        let wasDenied = denied
        let nowDenied = await ReminderScheduler.isDenied()
        if app.settings.reminderOn || wasDenied {
            denied = nowDenied
        }
        if rescheduleIfNowAllowed && wasDenied && !nowDenied && app.settings.reminderOn {
            library.rescheduleReminders()
        }
    }

    /// Turning it on asks for permission first; if that's refused the toggle stays off.
    private func setReminder(_ on: Bool) async {
        let s = app.settings
        var allowed = on
        if on {
            allowed = await ReminderScheduler.requestPermission()
            denied = !allowed
            library.mockHistory.refreshTimers()
        } else {
            denied = false
        }
        app.setReminder(on: allowed, hour: s.reminderHour, minute: s.reminderMinute)
        library.rescheduleReminders()
    }

    private func export(omittingUnreadable: Bool) {
        do {
            exportDocument = try BackupDocument(bundle: library.makeBackup(omittingUnreadable: omittingUnreadable))
            showExporter = true
        } catch BackupError.unreadableSave(let modes) {
            unreadableModes = modes
        } catch {
            statusMessage = "Couldn't prepare backup: \(error.localizedDescription)"
        }
    }

    private func handleImport(_ result: Result<URL, any Error>) {
        switch result {
        case .failure(let error):
            statusMessage = "Couldn't open file: \(error.localizedDescription)"
        case .success(let url):
            Task {
                do {
                    pendingImport = try await BackupCodec.read(from: url)
                } catch {
                    statusMessage = error.localizedDescription
                }
            }
        }
    }
}
