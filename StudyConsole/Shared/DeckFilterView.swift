import SwiftUI

/// Courses and their units. A course row takes the whole course or clears it; a unit row narrows
/// its course to the picked units. Nothing picked means everything.
struct DeckFilterView: View {
    let courses: [String]
    let units: [DeckUnit]
    let filter: DeckFilter
    let count: (DeckUnit) -> String?
    let onChange: (DeckFilter) -> Void

    var body: some View {
        List {
            Section {
                Button { onChange(DeckFilter()) } label: {
                    row("Everything", symbol: filter.isEmpty ? "checkmark.circle.fill" : "circle", detail: nil)
                }
            }
            ForEach(courses, id: \.self) { course in
                Section {
                    Button { onChange(Deck.toggleCourse(filter, course)) } label: {
                        row(course, symbol: symbol(Deck.selection(filter, course: course)), detail: nil)
                            .font(.headline)
                    }
                    .accessibilityValue(value(Deck.selection(filter, course: course)))
                    ForEach(units.filter { $0.course == course }, id: \.self) { unit in
                        let on = Deck.isUnitOn(filter, course: course, unit: unit.unit)
                        Button { onChange(Deck.toggleUnit(filter, course: course, unit: unit.unit)) } label: {
                            row(unit.label, symbol: on ? "checkmark.circle.fill" : "circle", detail: count(unit))
                                .padding(.leading, 28)
                        }
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
        }
        .tint(.primary) // row text stays plain; check marks use the asset accent, since Color.accentColor follows the tint
    }

    private func row(_ title: String, symbol: String, detail: String?) -> some View {
        HStack {
            Image(systemName: symbol)
                .foregroundStyle(symbol == "circle" ? AnyShapeStyle(.tertiary) : AnyShapeStyle(Color(.accent)))
            Text(title)
            Spacer()
            if let detail { Text(detail).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary) }
        }
        .contentShape(.rect)
    }

    private func symbol(_ selection: CourseSelection) -> String {
        switch selection {
        case .off: "circle"
        case .all: "checkmark.circle.fill"
        case .some: "minus.circle.fill"
        }
    }

    private func value(_ selection: CourseSelection) -> String {
        switch selection {
        case .off: "off"
        case .all: "all units"
        case .some: "some units"
        }
    }
}
