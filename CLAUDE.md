# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A native iOS app (Swift, SwiftUI) that ports the **Study Console** web app in
`~/Documents/professional_machine_learning_engineer/quiz-app` (Next.js) and adds features that suit a phone.
`~/Documents/professional_machine_learning_engineer/CLAUDE.md` is the detailed spec for every behaviour
below. The app is `StudyConsole.xcodeproj` at the repo root (see Xcode below).

The web app is fully offline, with no accounts and no backend. It serves three sources:

| Source | Web route | Data, in `quiz-app/data/` | Size |
|---|---|---|---|
| Google Professional ML Engineer exam bank | `/pmle` | `questions.json` | 417 questions, 6 exam sections |
| AWS AI Practitioner (AIF-C01) exam bank | `/aif` | `aif-questions.json` | 533 questions, 5 exam domains |
| MSc Data Science & AI flashcards (SM-2) | `/dsai/flashcards` | `cards.json` | 1,813 cards, 4 courses, 42 units |
| MSc DSAI multiple choice | `/dsai/quiz` | `dsai-questions.json` | 853 questions, same units |
| MSc DSAI revision notes | `/dsai/notes` | `notes.json` | 47 HTML pages |

PMLE and AIF-C01 are one quiz screen over two banks. The DSAI modes share nothing with them but the theme.

## The web repo owns the content

- **This project is the iOS app only: never edit the web repo from here.** The user keeps using both apps,
  and each keeps its own progress; there is no sync between them.
- The JSON files are generated and hand-corrected in the web repo (PDF extractors, `npm run cards|mcq|notes`,
  its `/dsai-sync` command), and new DSAI lectures land there often. The user copies updated files into
  this project by hand. Treat the copies here as read-only, and expect any of them to be replaced by a
  newer one: no code or test may depend on an item count or position (the web's `lib/format.test.ts`
  pins exact counts; don't port those assertions).
- Exam-section titles, real exam weights and `PASS_MARK = 70` live in code, not in the JSON
  (`quiz-app/lib/domains.ts`). DSAI course and unit labels are derived from the data (`lib/dsai.ts`); never
  hardcode them.

## What the port must keep

The web `quiz-app/lib/*.ts` modules are pure functions, and their `lib/*.test.ts` files are the test cases
to port.

- **Progress is keyed by item id, never by position.** PMLE/AIF ids are the dumps' own question numbers
  (AIF skips the HOTSPOT questions, so it has gaps: never renumber). DSAI card and question ids are 12-hex
  content hashes that survive a rebuild. On load, coerce stored values into range as each web `load()`
  does, but unlike the web, keep saved entries for ids missing from the current files and ignore them: a
  partial manual copy must never erase history. Counts iterate the bank, never the saved entries.
- **SM-2 scheduler** (`lib/srs.ts`, Anki's parameters): pure, with `now` passed in. Grade-button labels are
  `schedule()` run four times (`previewIntervals`), so a label can't disagree with the tap. Graduating
  intervals are never fuzzed; review fuzz is seeded off the card id. Reviews fall due at local midnight;
  learning steps are minute-precise. Daily limits (default 20 new, 200 reviews) count what was already done
  today. A card still in learning goes back 3 places in the queue, not to the front.
- **Hashes and the shuffle LCG** (`seedFrom` in `lib/srs.ts`, `lib/present.ts`, `lib/mcq-present.ts`) rely on
  JS `Math.imul` / `>>> 0` over UTF-16 code units. Port them with `UInt32` wrapping operators (`&*`, `&+`):
  Swift's plain `*` traps on overflow.
- **Shuffle is always on**, for question order and for options. Answers are stored and scored in the
  original option labels; only the view is relabelled A, B, C. PMLE/AIF explanations that cite "Option X"
  (or, unlike the web, "(X)" and "X (…)") are remapped to the shown letter. A review note keeps its letters and says
  where each one moved, since a bare "A" can be the article. The DSAI decks are written never to cite a letter.
- **Scoring:** more than one answer letter means multi-select, scored by exact set match.
- **Doubtful questions:** `needsReview` means "do not trust this answer". Show a warning badge and, once the
  answer is revealed, the `reviewNote`. Show a `reference` as a link only if it is an absolute http(s) URL
  (`parseReferences` in `lib/format.ts`).
- **Text markup:** PMLE/AIF options flatten numbered steps onto one line and explanations run together;
  `lib/format.ts` re-splits both and pulls ```-fenced code out of stems. DSAI text has inline `` `code` `` and
  ~3,500 `$LaTeX$` formulas, with `\$` for a literal dollar (`lib/rich.ts`). Notes are sanitised HTML with
  `$$…$$` / `\(…\)` math (`lib/notes-math.ts`), written in Cantonese (Traditional Chinese) mixed with English.
- **Deck filter** (`lib/deck.ts`): whole courses, plus units that narrow their course. An empty filter means
  everything, and a filter that matches nothing falls back to the whole deck, never an empty run.
- **Colour:** green and red mean right and wrong, nothing else. Exam sections are not colour-coded; a
  section's score is coloured against `PASS_MARK`.

## Xcode

- Toolchain on this machine: Xcode 27.3, Swift 6.4, iOS 27.3 simulators (iPhone 18 Pro, iPad Pro 13-inch (M5), …).
- Build, test and preview through the Xcode MCP tools, as the user asked: `XcodeOpenWorkspace` first (the
  other tools need the workspace id it returns), then `BuildProject`, `RunSomeTests` / `RunAllTests` (test
  ids from `GetTestList`), `RenderPreview`, and `XcodeRefreshCodeIssuesInFile` for quick per-file errors.
- Project: `StudyConsole.xcodeproj` (Xcode 27's `project.xcproj` format), scheme `StudyConsole`, app target
  `StudyConsole/`, Swift Testing target `StudyConsoleTests/` (hosted in the app, so `Bundle.main` is the app).
  `StudyConsoleUITests/` is deliberately empty. iOS 27.3 minimum and Swift 5 language mode, both kept on
  purpose; default actor isolation `MainActor` in the app: declare models and pure logic `nonisolated`.
- Folders are synchronized: every file under `StudyConsole/` and `StudyConsoleTests/` is in its target with
  no project edit, and resources land flat in the bundle root, so resource file names must be unique.
- Run one suite: `RunSomeTests` with target `StudyConsoleTests` and id `<Suite>` (or `<Suite>/<test>()`).
  Terminal fallback: `xcodebuild test -scheme StudyConsole -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -only-testing:StudyConsoleTests/<Suite>`.
- Refresh the data after the web repo changes it (then rebuild):
  `cp ~/Documents/professional_machine_learning_engineer/quiz-app/data/{questions,aif-questions,cards,dsai-questions,notes}.json StudyConsole/Content/`

## Architecture

- Feature folders under `StudyConsole/`: `App/` (entry, tabs, `Library` that loads the data and owns one store
  per mode), `Content/` (the five JSON files, Codable models, `ExamBank` sections), `Shared/`, `Quiz/`,
  `Flashcards/`, `Notes/` (reader plus `Web/` with KaTeX and `notes.css`), `Today/` (also settings and
  `Backup`), `DSAI/` (also `DSAILink`, notes ↔ cards/MCQs matched by unit label), `Search/` (offline search
  over every source), `Analytics/` (activity, exam readiness, SRS maturity, forecast, leeches). Timed mock
  exams are `Quiz/MockExam` and `MockExamView`.
- `MockHistory.drafts` holds optional checkpoints by bank. Save the result and remove its draft in one write.
  Missed-question retries use an in-memory `QuizStore` and leave regular practice answers untouched.
- `MockTimerScheduler` uses each running draft’s deadline for local alerts and the `MockTimerExtension` Live
  Activity. `MockTimerShared/` belongs to both targets. Daily reminders use separate notification IDs.
- Use `Library.openStudyNote` from a quiz or flashcard so Back returns there. Use `openNote` for global navigation.
- Text size (`AppSave.textSize`, nil follows iOS) is set on the window scene's `traitOverrides`: sheets ignore a root
  `.dynamicTypeSize`. The notes page gets the same size as `--note-size`, times its own `--note-scale`.
- Anything that erases progress asks in an `.alert` with Cancel. Other choices use a `.confirmationDialog` attached to
  the button that opens it, since iOS points the box at the view it is attached to.
- `Library` builds one shared offline search index after loading the study banks and notes.
- Pure ports of the web `lib/` live in `Shared/` (`Hash`, `Format`, `Rich`, `DeckFilter`), `Quiz/` (`Presenter`,
  `QuizRun`) and `Flashcards/` (`SRS`); their tests port the web's test cases plus parity values from node.
- `@Observable` main-actor stores (`QuizStore`, `FlashcardStore`, `AppStore`, `MockHistoryStore`) save JSON in
  Application Support through `SaveFile` on every change; an unreadable file is renamed `*.corrupt-<time>.json`,
  never overwritten, and while it's there export asks before leaving that mode out.
- Backup restore (`Library.restoreBackup`) stages every file, journals the swap (`restore-journal.json`), then
  hard-links/renames via `SaveSwap`. `RestoreJournal.recover()` runs before any store loads; if it fails the app
  shows only a retry screen, so nothing is saved over files it will put back. `BackupCodec.decode` rejects a
  section missing any field the exporter writes, so a new save field must stay optional or get a migration.
- DSAI formulas: SwiftMath draws them into inline images (`MathImage`, `RichText`); `LaTeXCompat.rewrites` maps
  any command SwiftMath lacks, and `MathTests/everyBundledFormulaParses` fails on a formula it can't parse.
- Notes: a SwiftUI `WebView` served from `studyconsole://notes/` by a scheme handler (bundled KaTeX
  auto-render, `notes.css`); a `file://` base would make WebKit drop `/dsai/notes/…` links as outside the sandbox.
- Add a package with `xcrun xcodeproj pkg add <url> --from <version> --product <name> --target StudyConsole`
  (the project file is Xcode 27's `project.xcproj` format). After moving or editing it outside Xcode, close and
  reopen the workspace in the MCP. A build started right after creating a file can miss it; build again.
