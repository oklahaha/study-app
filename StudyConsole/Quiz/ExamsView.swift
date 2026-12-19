import SwiftUI

/// The Exams tab: the two certification banks.
struct ExamsView: View {
    @Environment(Library.self) private var library

    var body: some View {
        List {
            row(.pmle, library.pmle, route: .pmle)
            row(.aif, library.aif, route: .aif)
        }
        .navigationTitle("Exams")
    }

    private func row(_ bank: ExamBank, _ state: Loaded<QuizStore<ExamQuestion>>, route: ExamRoute) -> some View {
        NavigationLink(value: route) {
            VStack(alignment: .leading, spacing: 4) {
                Text(bank.title).font(.headline)
                Text(bank.subtitle).font(.subheadline).foregroundStyle(.secondary)
                switch state {
                case .loading: ProgressView()
                case .failed(let message): Text(message).font(.footnote).foregroundStyle(.secondary)
                case .ready(let store): Text(store.summary).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
    }
}

/// An exam bank's quiz, once its file has loaded.
struct ExamQuizScreen: View {
    let route: ExamRoute
    @Environment(Library.self) private var library

    var body: some View {
        let bank: ExamBank = route == .pmle ? .pmle : .aif
        LoadedView(route == .pmle ? library.pmle : library.aif) { store in
            QuizView(store: store, title: bank.code) {
                SectionsView(store: store, bank: bank)
            } card: { question in
                ExamCardView(question: question, store: store, bank: bank)
            }
        }
    }
}
