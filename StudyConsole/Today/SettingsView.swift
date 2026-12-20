import SwiftUI

/// App settings: appearance and the daily reminder.
struct SettingsView: View {
    @Environment(AppStore.self) private var app
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var denied = false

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
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .presentationDetents([.medium, .large])
            .task {
                if app.settings.reminderOn { denied = await ReminderScheduler.isDenied() }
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

    /// Turning it on asks for permission first; if that's refused the toggle stays off.
    private func setReminder(_ on: Bool) async {
        let s = app.settings
        var allowed = on
        if on {
            allowed = await ReminderScheduler.requestPermission()
            denied = !allowed
        } else {
            denied = false
        }
        app.setReminder(on: allowed, hour: s.reminderHour, minute: s.reminderMinute)
        library.rescheduleReminders()
    }
}
