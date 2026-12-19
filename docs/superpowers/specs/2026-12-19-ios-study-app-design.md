# Study Console for iPhone: design

2026-12-19 · Draft for approval

## Intent

An iPhone app, in Swift and SwiftUI, that does everything the Study Console web app does
(`~/Documents/professional_machine_learning_engineer/quiz-app`) and adds three things a phone app does
better. The web app covers the Google PMLE and AWS AI Practitioner (AIF-C01) exam banks, plus the MSc DSAI
flashcards, multiple choice and revision notes.

Why: the user wants "an iOS app to help me study". My reading, which they didn't correct, is a study app
that lives on the phone, works offline and nudges them to study, rather than a site they have to remember
to open. They keep using the web app alongside it.

The web app's `CLAUDE.md` (`~/Documents/professional_machine_learning_engineer/CLAUDE.md`) and its
`quiz-app/lib/*.ts` modules are the spec for every behaviour this document says to port. This project's
`CLAUDE.md` summarises what must not change.

## Decided by the user

- Both apps stay in use, and **each keeps its own progress: no sync**. This project is the iOS app only;
  the web repo is never modified.
- **Content is updated by hand**: the user copies new versions of the web app's data files into this
  project and rebuilds.
- New in v1: **Today tab with a study streak**, **daily reminder**, **wrong answers only**. A timed mock
  exam is not in v1.
- Swift, built and tested through the Xcode MCP.

Everything else below is my call, open to correction.

## Goals

1. Everything the web app does for studying, offline (see Screens).
2. The three new features.
3. Progress that survives every content update.

## Non-goals

- Progress sync with the web app, iCloud, accounts, any server or network call.
- Editing or generating content in the app.
- Mock exam, Home Screen widget, search, bookmarks (later candidates).
- A dedicated iPad layout: the app runs on iPad, adapted by SwiftUI.
- Web-only features: the style toggle, deep-link URLs, keyboard shortcuts, cross-tab storage sync.

## Anti-goals (failures even if everything else works)

- Losing or scrambling progress when a data file is replaced, including by an incomplete or older copy.
- A grade button showing an interval different from what tapping it schedules.
- A crash or blank text caused by content: a malformed copied file, or a formula the renderer can't draw.
- Green or red meaning anything other than right or wrong.
- A reminder on a day when nothing is due.

## Constraints

- Xcode 27.3, Swift 6.4 (Swift 6 language mode), iOS 27.3 simulators.
- Minimum iOS 26.0: it installs on a phone not yet on iOS 27, and SwiftUI's `WebView` needs 26.
- The Apple account type is unknown, so no capability that needs the paid developer program (no iCloud,
  no push). Reminders are local notifications.
- Fully offline. One third-party package: SwiftMath (`https://github.com/mgriebling/SwiftMath.git`,
  product `SwiftMath`, MIT). KaTeX 0.16.22 is bundled for the notes, copied from
  `quiz-app/node_modules/katex/dist/` (`katex.min.css`, `katex.min.js`, `contrib/auto-render.min.js`, the
  `.woff2` fonts).

## Approaches: how to draw the maths

DSAI cards and questions hold ~3,500 inline `$…$` formulas using 70 distinct commands (`\text`, `\frac`,
Greek letters, `\hat`, `\bar`, `\sqrt`, `\mathbf`, `\binom`, seven `bmatrix`, …). The notes hold ~4,700
more (`pmatrix`, `cases`, `aligned`, `\boldsymbol`, …).

- **A. Native SwiftUI screens, SwiftMath for formulas, notes in a web view with KaTeX. Chosen.** Native
  scrolling, Dynamic Type and VoiceOver, with one dependency. Risk: SwiftMath may not support some
  command. A content test over every formula catches that, a small rewrite table fixes it, and a formula
  that still can't be drawn shows its source text.
- B. Native screens, but every text block containing a formula is a small KaTeX web view. Exact parity
  with the website, but a DSAI question has up to ~10 such blocks: web-view sizing and scrolling get
  janky, and it stops feeling native.
- C. Wrap the website in a web view. Rejected: not a Swift app.

The user handed over the how; A is my pick.

## Screens

Tab bar: **Today · Exams · DSAI**. App name "Study Console". Native iOS look; light and dark follow the
system. Colour rules from the web: green and red only for right and wrong; amber for "review" warnings and
the notes' exam callouts; exam sections neutral, with a section's score coloured against `PASS_MARK` (70%).

### Today

- **Streak**: consecutive days with at least one study action (a flashcard graded, or a question checked in
  any quiz). Not having studied yet today doesn't break it: until today ends, the streak counts up to
  yesterday. Also shows today's action count.
- **Flashcards**: "N to study now", the length of the queue the flashcard screen would build at this
  moment (same deck filter, limits and that day's counts). Start opens the flashcards.
- **Continue** rows for PMLE, AWS and the DSAI quiz: answered out of total, accuracy and wrong count, each
  over the whole bank. Tapping one opens that quiz where it left off.
- A settings button in the toolbar opens app settings: the daily reminder.

### Exams: PMLE and AWS AI Practitioner

One quiz screen serves both banks (the web's `PracticeApp` and `QuestionCard`); each bank has its own save
file.

- One question at a time. The stem shows prose, and any fenced code block as a horizontally scrolling
  monospaced block. Options are tappable rows: single choice, or "choose N" when a question has N > 1
  answers. Check becomes available once as many options are picked as the question has answers.
- After checking: the correct option(s) marked green, a wrong pick red, the verdict, the explanation in
  paragraphs (`splitExplanation`), its further-reading titles, reference links (absolute http(s) only,
  opened in Safari), and the review note for `needsReview` questions, which also carry a "review" badge
  before answering.
- An option whose text is a numbered list renders one step per line (`parseNumberedSteps`); anything
  else renders verbatim.
- Header: position in the run, accuracy, answered/right/wrong counts. Previous and Next; Next also appears
  after checking. Jump to a question number. **Try again** clears the current question's answer (the
  web's `clearCurrent`).
- **Map**: a grid of every question in the run, marked unanswered, right or wrong; tap one to jump to it.
- **Sections**: each exam-guide section's accuracy next to its real exam weight. Selecting sections
  filters the run (none selected = all). Titles, weights and blurbs come from `lib/domains.ts` (`DOMAINS`,
  `AIF_DOMAINS`), copied into Swift.
- **Wrong only**: see below. **Reset**, after a confirmation, clears answers and reshuffles questions and
  options.
- Questions and options are always shuffled. Answers are saved in the original option labels, and an
  explanation's "Option X" references are remapped to the displayed letters (`lib/present.ts`).

### DSAI

A list: Flashcards, Quiz, Notes, each with its count.

**Flashcards** (web `FlashcardApp`, `Flashcard`, `lib/srs.ts`):

- New, learning and due counts. The front; tap to show the back; then Again, Hard, Good and Easy, each
  labelled with the interval it schedules (`previewIntervals`).
- Undo the last grade (one step, in memory).
- Deck filter: courses, each opening into its units; picking a unit narrows its course (`lib/deck.ts`).
  The DSAI quiz uses the same filter.
- Limits: new cards per day (default 20), reviews per day (default 200), and Reset review history (after a
  confirmation).
- Empty queue: "Done for now" and when the next card is due.

**Quiz** (web `DsaiQuizApp`, `McqCard`): the exam quiz's behaviour without sections, review notes or
references, plus a **Hint** before checking and **each option's own explanation** under it after
checking. Course/unit filter, Map, jump, Try again, Reset and Wrong only.

**Notes**: lectures grouped by course, with course titles from the data. A lecture opens a reader: its
HTML in a web view with the web's notes styling, the bundled KaTeX auto-render (`$$…$$` display, `\(…\)`
inline; a lone `$` is prose; `pre` and `code` skipped), and `lang="zh-HK"` so the Cantonese text gets Hong
Kong glyphs. A Contents menu jumps to each heading (`headings`, ids `s1…`). Previous and next lecture within
the course. Links to `/dsai/notes/<slug>` open that lecture in the app, http(s) links open in Safari, and
anything else is blocked.

### Wrong answers only (new)

- A "Wrong only (N)" toggle in all three quizzes, next to the filter. N counts questions in the current
  filter whose saved answer is wrong; an unanswered question isn't wrong.
- Turning it on starts a run of those questions, in the saved shuffled order, at the first one. Each is
  shown fresh, with the old answer hidden, and checking replaces the saved answer. The latest attempt is
  the one that counts everywhere (accuracy, Map, Sections, Today), as with Try again on the web.
- The run is fixed when it's built: a question answered right stays in it until the toggle, the filter or
  re-entering the quiz rebuilds it, so the list doesn't move under the user.
- Nothing wrong: an empty state ("No wrong answers here") with a button that turns the toggle off. It
  never falls back to all questions.
- The toggle is saved with the quiz's other state.

### Daily reminder (new)

- In settings, off by default. Turning it on asks for notification permission; if that's denied, say how to
  allow it in the Settings app.
- A time picker, default 7:00 pm.
- The notification reads "N flashcards to study", where N is the queue the flashcard screen would build at
  that time. No notification on a day where N is 0.
- Local notifications only. Whenever the app goes to the background, and when the setting changes, remove
  pending reminders and schedule one per day for the next 14 days, each with its own N. If the app isn't
  opened for 14 days, reminders stop until it is.
- Tapping the notification opens the Today tab.

## How it's built

### Project

- Xcode project `StudyConsole` in this folder, created with the Xcode MCP: one iOS app target and one Swift
  Testing test target. SwiftMath through Swift Package Manager.
- Once it exists, add to `CLAUDE.md`: the scheme, the build and test commands, and the one-line command
  that copies the data files in.

### Content

- The five web data files (`questions.json`, `aif-questions.json`, `cards.json`, `dsai-questions.json`,
  `notes.json`) are bundled unchanged, in one folder the user replaces by hand. The builder makes the first
  copy from `quiz-app/data/`.
- Codable models mirror `lib/questions.ts`, `lib/cards.ts`, `lib/mcq.ts` and `lib/notes.ts`; `reference`,
  `reviewNote` and `source` are optional.
- Each file is decoded on first use by its mode. A file that won't decode shows an error screen in that
  mode, naming the file and the error; the other modes still work. A question whose answers name no option,
  or that has fewer than two options, is skipped rather than trusted.
- Courses and units are derived from the data (`lib/dsai.ts`: `deriveUnits`, `unitLabel`), sorted with
  numeric-aware comparison. Nothing counts on a fixed number of items.

### Logic: pure Swift, ported from the web `lib/`

- The scheduler (`srs.ts`), deck filter (`deck.ts`), option presenters (`present.ts`, `mcq-present.ts`),
  text formatting (`format.ts`, `rich.ts`), section filter (`filterByDomain` in `domains.ts`) and
  saved-state parsing (`practice-store.ts`). Port their tests, except assertions about exact bank counts.
- New, each with tests: the streak, the wrong-only run and the reminder counts.
- Hashes and the LCG use `UInt32` wrapping arithmetic over UTF-16 code units, which is what JS
  `Math.imul`, `>>> 0` and `charCodeAt` do.
- Days follow the local calendar (`Calendar.current`), with calendar day arithmetic.

### State and saving

- One `@Observable`, main-actor store per mode (PMLE quiz, AWS quiz, DSAI quiz, flashcards), and one for
  the app (reminder settings and the streak's activity log).
- Each store saves a JSON file in Application Support, with an atomic write on every change. The contents
  follow the web's saved state, with every order stored as ids. A quiz saves its full-bank order of ids,
  position, answers by id in original labels, option seed, filter and wrong-only flag. The flashcards save
  card states by id, the per-day log (`newDone`, `reviewsDone`), limits, filter and shuffle seed. The app
  store saves the reminder setting and a per-day count of study actions.
- Loading follows the web's `load()` with one deliberate change: **saved entries for ids missing from the
  current files are kept, not deleted, and ignored.** A mistaken partial copy can then never erase history,
  and restoring the right file brings it back. Every count iterates the current bank, never the saved
  entries. New ids are dealt into the saved order at random positions, numbers are coerced into range, and
  filter entries that no longer exist are ignored.
- A save file that can't be read is renamed aside (`.corrupt`) and the mode starts fresh; it is never
  overwritten.
- Resetting a mode doesn't touch the streak.

### Rendering

- **Rich text** (all DSAI text) is split with `splitInline`. Text runs are `Text`; code runs are monospaced
  with a subtle background. A formula is drawn by SwiftMath into an image at the current text size and
  colour and placed inline in the text, offset so it sits on the baseline; images are cached per formula,
  size and colour. Before parsing, a small rewrite table maps commands SwiftMath lacks to equivalents. A
  formula that still won't parse shows as its source in monospaced text. VoiceOver reads a formula's
  source.
- **Exam text** has no LaTeX: plain text with the paragraph, step and code-block layout above.
- **Notes**: a SwiftUI `WebView` loads a local template (KaTeX CSS, KaTeX, auto-render, and notes CSS ported
  from the web's `app/globals.css`) holding the page's HTML, with a bundle base URL so local files resolve.
  It scrolls to a heading with a script call. Dark mode comes from CSS `prefers-color-scheme`.

### Testing and checking

- Swift Testing unit tests for all the logic above.
- Content tests over the bundled files: each file decodes, ids are unique, and every DSAI formula parses
  with SwiftMath. A failure lists the formulas by item id; fix it by extending the rewrite table, never by
  editing the data.
- Build and test through the Xcode MCP (`BuildProject`, `RunAllTests` / `RunSomeTests`). Check screens
  with `RenderPreview` and in the iPhone 18 Pro simulator.

## Left to the builder

- Visual details within the native look, SF Symbols, the app icon, file layout and type names.
- Whether Map, Sections and the filters are sheets or inline.
- Which notes CSS rules to port.
- Exact API names, confirmed with the Xcode MCP's `DocumentationSearch` once the project is open: SwiftUI
  `WebView` / `WebPage`, embedding an image in `Text`, and how SwiftMath renders to an image (its README
  documents `MTMathUILabel` and `MTMathListBuilder`, not an image API).
- The bundle identifier and signing team; the user picks their own team when installing on their phone.
