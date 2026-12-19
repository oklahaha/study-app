import Foundation
import Testing
@testable import StudyConsole

/// A port of the web app's lib/format.test.ts, same names and inputs. The bank-wide tests that pin
/// exact counts (its lines 81, 129, 168) are not ported: the data files are replaced by hand.
struct FormatTests {
    @Test("splits a numbered procedure onto one step per line")
    func splitsNumberedProcedure() {
        let r = Format.parseNumberedSteps(
            "1. Create a Vertex Al managed dataset 2. Use a Vertex Ai training pipeline to train your model 3. Generate batch predictions in Vertex Al")
        #expect(r?.steps == [
            "Create a Vertex Al managed dataset",
            "Use a Vertex Ai training pipeline to train your model",
            "Generate batch predictions in Vertex Al",
        ])
    }

    @Test("accepts the dump's dotless markers ('2 Schedule')")
    func acceptsDotlessMarkers() {
        let r = Format.parseNumberedSteps(
            "1. Enable request-response logging on Vertex Al Endpoints. 2 Schedule a TensorFlow Data Validation job 3. Execute model retraining")
        #expect(r?.steps.count == 3)
        #expect(r?.steps[1] == "Schedule a TensorFlow Data Validation job")
    }

    @Test("keeps prose before the first step as the lead")
    func keepsLead() {
        let r = Format.parseNumberedSteps("For each model: 1. Train it. 2. Deploy it.")
        #expect(r?.lead == "For each model:")
        #expect(r?.steps == ["Train it.", "Deploy it."])
    }

    @Test("does not split on a quantity inside a step")
    func quantityInsideStep() {
        let r = Format.parseNumberedSteps("1. Create a cluster with 2 n1-highcpu-64 machines. 2. Deploy the model to it.")
        #expect(r?.steps == ["Create a cluster with 2 n1-highcpu-64 machines.", "Deploy the model to it."])
    }

    @Test("does not split on a version number inside a step")
    func versionInsideStep() {
        let r = Format.parseNumberedSteps("1. Install Python 3. 2. Train the model. 3. Deploy it.")
        #expect(r?.steps == ["Install Python 3.", "Train the model.", "Deploy it."])
    }

    @Test("bails out when the source skips a number")
    func bailsOnSkippedNumber() {
        #expect(Format.parseNumberedSteps("1. Create the dataset. 2. Train the model. 4. Deploy the model.") == nil)
    }

    @Test("bails out on a list longer than the supported step count")
    func bailsOnLongList() {
        #expect(Format.parseNumberedSteps((1...25).map { "\($0). step" }.joined(separator: " ")) == nil)
    }

    @Test("leaves non-lists verbatim")
    func leavesNonLists() {
        #expect(Format.parseNumberedSteps("2 GPUs are needed. Use an n1-standard-8 machine.") == nil)
        #expect(Format.parseNumberedSteps("1. Just the one step.") == nil)
        #expect(Format.parseNumberedSteps("You want to minimize training cost. What should you do?") == nil)
        #expect(Format.parseNumberedSteps("") == nil)
    }

    @Test("ignores footnote digits in explanation prose")
    func ignoresFootnotes() {
        #expect(Format.parseNumberedSteps(
            "Option A is correct because using F-score where recall is weighed more than precision is a suitable metric1. When the data is imbalanced, the positive class is the minority class2.") == nil)
    }

    @Test("splits a fenced listing out of the stem, keeping its indentation")
    func splitsFencedListing() {
        #expect(Format.splitCodeBlocks("Using this code:\n\n```python\nmodel.add(Dense(\n    256))\n```\n\nHow many weights?") == [
            .text("Using this code:"),
            .code("model.add(Dense(\n    256))"),
            .text("How many weights?"),
        ])
    }

    @Test("a stem without a fence is one text segment")
    func stemWithoutFence() {
        #expect(Format.splitCodeBlocks("You want to minimize training cost. What should you do?")
                == [.text("You want to minimize training cost. What should you do?")])
    }

    @Test("leaves an unterminated fence in the prose")
    func unterminatedFence() {
        let segments = Format.splitCodeBlocks("Given ```python\nmodel.fit()\nwhat happens?")
        #expect(segments.count == 1)
        guard case .text = segments.first else {
            Issue.record("expected a text segment, got \(segments)")
            return
        }
    }

    @Test("splits reference URLs and collapses duplicates")
    func referencesSplitAndDedupe() {
        #expect(Format.parseReferences("https://cloud.google.com/a https://cloud.google.com/b")
                == [URL(string: "https://cloud.google.com/a")!, URL(string: "https://cloud.google.com/b")!])
        #expect(Format.parseReferences("https://x.dev/a https://x.dev/a") == [URL(string: "https://x.dev/a")!])
        #expect(Format.parseReferences(nil) == [])
        #expect(Format.parseReferences("   ") == [])
    }

    @Test("drops any reference that is not an absolute http(s) URL")
    func referencesDropUnsafe() {
        #expect(Format.parseReferences("javascript:alert(1)") == [])
        #expect(Format.parseReferences("data:text/html;base64,PHNjcmlwdD4=") == [])
        #expect(Format.parseReferences("/docs/relative") == [])
        #expect(Format.parseReferences("cloud.google.com/no-scheme") == [])
        #expect(Format.parseReferences("javascript:alert(1) https://cloud.google.com/ok") == [URL(string: "https://cloud.google.com/ok")!])
    }

    @Test("starts a paragraph at each sentence that opens with an option")
    func paragraphPerOption() {
        let e = Format.splitExplanation(
            "Option A is incorrect because it is slow. Option B is correct (it scales). Options C and D are both too costly.")
        #expect(e.paragraphs == [
            "Option A is incorrect because it is slow.",
            "Option B is correct (it scales).",
            "Options C and D are both too costly.",
        ])
    }

    @Test("does not break on an option named mid-sentence")
    func noBreakMidSentence() {
        #expect(Format.splitExplanation("Unlike option A, this works. It beats Option B in cost.").paragraphs.count == 1)
    }

    @Test("splits bracketed reference titles into a list and keeps welded ones whole")
    func furtherReading() {
        #expect(Format.splitExplanation("Use Vertex AI. References: [Vertex AI | Google Cloud] [TFX guide]").furtherReading
                == ["Vertex AI | Google Cloud", "TFX guide"])
        #expect(Format.splitExplanation("Use word2vec. References: Collaborative filtering Word2vec Cosine similarity").furtherReading
                == ["Collaborative filtering Word2vec Cosine similarity"])
        #expect(Format.splitExplanation("No references here.").furtherReading == [])
    }

    /// Line 219 of the web test, without its counts.
    @Test func everyBundledExplanationKeepsItsText() throws {
        let questions = try ContentLoader.load([ExamQuestion].self, file: "questions.json")
            + ContentLoader.load([ExamQuestion].self, file: "aif-questions.json")
        func squeezed(_ s: some StringProtocol) -> String { String(s.filter { !$0.isWhitespace }) }
        for q in questions {
            let text = q.explanation
            let body = text.ranges(of: #/\bReferences?:/#).last.map { text[..<$0.lowerBound] } ?? text[...]
            #expect(squeezed(Format.splitExplanation(text).paragraphs.joined()) == squeezed(body),
                    "Q\(q.id): explanation text lost or reordered")
        }
    }
}
