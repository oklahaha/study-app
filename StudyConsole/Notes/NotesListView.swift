import SwiftUI

/// The revision notes, one section per course in the data's order.
struct NotesListView: View {
    let notes: [Note]

    private var courses: [(course: String, title: String, notes: [Note])] {
        var order: [String] = []
        var byCourse: [String: [Note]] = [:]
        for note in notes {
            if byCourse[note.course] == nil { order.append(note.course) }
            byCourse[note.course, default: []].append(note)
        }
        return order.map { ($0, byCourse[$0]![0].courseTitle, byCourse[$0]!) }
    }

    var body: some View {
        List {
            ForEach(courses, id: \.course) { group in
                Section("\(group.course) · \(group.title)") {
                    ForEach(group.notes) { note in
                        NavigationLink(value: DSAIRoute.note(note.slug)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(note.unitLabel).font(.subheadline).foregroundStyle(.secondary)
                                Text(note.title)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Notes")
    }
}

/// The notes list, or one lecture, once notes.json has loaded.
struct NotesScreen: View {
    let slug: String?
    @Environment(Library.self) private var library
    @Environment(AppStore.self) private var app

    var body: some View {
        LoadedView(library.notes) { notes in
            if let slug {
                if let note = notes.first(where: { $0.slug == slug }) {
                    NoteReaderView(note: note, notes: notes, app: app)
                } else {
                    ContentUnavailableView("Lecture not found", systemImage: "book.closed",
                                           description: Text("\(slug) isn't in this copy of notes.json."))
                }
            } else {
                NotesListView(notes: notes)
            }
        }
    }
}
