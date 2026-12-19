import Foundation
import Testing
@testable import StudyConsole

struct SaveFileTests {
    @Test func roundTrips() throws {
        let file: SaveFile<QuizSave> = Fixtures.tempSave("quiz")
        let value = QuizSave(order: ["2", "1"], currentKey: "1", answers: ["2": ["B"]], optSeed: 7)
        try file.save(value)
        #expect(file.load() == value)
    }

    @Test func missingFileLoadsAsNil() {
        let file: SaveFile<QuizSave> = Fixtures.tempSave("quiz")
        #expect(file.load() == nil)
    }

    @Test func unreadableFileIsSetAsideNotLost() throws {
        let file: SaveFile<QuizSave> = Fixtures.tempSave("quiz")
        let dir = file.url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: file.url)

        #expect(file.load() == nil)
        #expect(!FileManager.default.fileExists(atPath: file.url.path))
        let aside = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .filter { $0.hasPrefix("quiz.corrupt-") && $0.hasSuffix(".json") }
        try #require(aside.count == 1)
        #expect(try Data(contentsOf: dir.appending(path: aside[0])) == Data("not json".utf8))
    }
}
