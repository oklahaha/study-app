import SwiftUI

/// The revision notes, searchable, with a Bookmarks section and read/bookmark indicators.
struct NotesListView: View {
    let notes: [Note]
    @Environment(AppStore.self) private var app
    @State private var query = ""

    private var filtered: [Note] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return notes }
        return notes.filter { note in
            note.title.localizedCaseInsensitiveContains(q)
                || note.unitLabel.localizedCaseInsensitiveContains(q)
                || note.course.localizedCaseInsensitiveContains(q)
                || note.courseTitle.localizedCaseInsensitiveContains(q)
                || note.headings.contains { $0.text.localizedCaseInsensitiveContains(q) }
        }
    }

    private var bookmarkedNotes: [Note] {
        let saved = app.bookmarkKeys(for: .notes)
        return filtered.filter { saved.contains($0.slug) }
    }

    private var courses: [(course: String, title: String, notes: [Note])] {
        var order: [String] = []
        var byCourse: [String: [Note]] = [:]
        for note in filtered {
            if byCourse[note.course] == nil { order.append(note.course) }
            byCourse[note.course, default: []].append(note)
        }
        return order.map { ($0, byCourse[$0]![0].courseTitle, byCourse[$0]!) }
    }

    var body: some View {
        List {
            if !bookmarkedNotes.isEmpty {
                Section("Bookmarked") {
                    ForEach(bookmarkedNotes) { note in
                        noteRow(note, showCourse: true)
                    }
                }
            }
            ForEach(courses, id: \.course) { group in
                Section("\(group.course) · \(group.title)") {
                    ForEach(group.notes) { note in
                        noteRow(note, showCourse: false)
                    }
                }
            }
        }
        .overlay {
            if filtered.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .searchable(text: $query, prompt: "Filter lectures and headings")
        .navigationTitle("Notes")
    }

    private func noteRow(_ note: Note, showCourse: Bool) -> some View {
        let saved = app.isBookmarked(.notes, key: note.slug)
        let read = app.isNoteRead(note.slug)
        let isLast = app.settings.lastOpenedNote == note.slug
        return NavigationLink(value: DSAIRoute.note(note.slug)) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(showCourse ? "\(note.course) · \(note.unitLabel)" : note.unitLabel)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if isLast {
                            Text("Last read")
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Color(.accent).opacity(0.14), in: .capsule)
                                .foregroundStyle(Color(.accent))
                        }
                    }
                    Text(note.title)
                }
                Spacer()
                if saved {
                    Image(systemName: "bookmark.fill")
                        .font(.caption)
                        .foregroundStyle(Color(.accent))
                } else if read {
                    Image(systemName: "checkmark")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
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
