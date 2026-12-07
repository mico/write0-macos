# write0 for macOS

A native Mac version of [write0](https://write.omarbadri.dev/), built with SwiftUI and AppKit. Like [iA Writer](https://ia.net/writer), it edits plain Markdown files on disk and keeps the interface out of your way.

## Features

- **Plain files.** Opens and saves `.md`, `.markdown` and `.txt` documents. Autosave, Versions, Revert, tabs, iCloud Drive and Open Recent come from macOS.
- **Markdown styling in place.** Markup stays visible but fades back. Heading `#` markers hang in the left margin so the text lines up. Bold, italic, code, links and quotes take on their formatting as you type.
- **Focus Mode** (⌘D). Dims everything except the current sentence or paragraph.
- **Typewriter Mode** (⌥⌘T). Keeps the line you're writing centered in the window.
- **Syntax Highlight** (⌥⌘S). Colors adjectives, nouns, adverbs, verbs and conjunctions using Apple's NaturalLanguage framework. You can turn each word class on or off in Settings.
- **Style Check** (⌥⌘K). Marks passive voice, weak verbs, adverbs, filler words, hidden verbs, complex words and clichés. Uses the same rules as the web app. Hover a mark to see why it was flagged.
- **Live preview** (⌘R). A side-by-side HTML preview that scrolls with the editor. Links open in your browser.
- **Export.** HTML (⇧⌘E), paginated A4 PDF (⌥⌘E) and Print (⌘P).
- **Writing comforts.** A centered column with adjustable line length, Mono/Sans/Serif fonts, a thick blue caret, and chrome that fades while you type. Pressing Return continues a list, and Tab/⇧Tab nests list items. The Format menu has Markdown shortcuts: ⌘B, ⌘I, ⌘K, ⌘1–⌘6 and more.
- **Light and dark.** Follows the system appearance, or you can pick one in Settings.

## Build & run

Requires macOS 15 or later and Xcode 16 or later (Swift 6 toolchain).

```bash
scripts/build-app.sh --open
```

This builds a release binary and assembles an ad-hoc-signed `build/write0.app`. To install it, drag the app into `/Applications`.

To work on the code, open `Package.swift` in Xcode, or run:

```bash
swift build
swift test
```

## Layout

```text
.
├── Package.swift
├── Sources/
│   ├── Write0Core/        # UI-free, unit-tested logic
│   │   ├── MarkdownHTML.swift     # Markdown → safe HTML (CommonMark + GFM tables/tasks/strikethrough)
│   │   ├── MarkdownSyntax.swift   # Editor syntax scanner (spans + per-line layout hints)
│   │   ├── StyleCheck.swift       # Style rules (mirrors constants.ts)
│   │   ├── TextAnalysis.swift     # Stats, parts-of-speech tagging, sentence finding
│   │   └── HTMLTemplate.swift     # Preview / export HTML + CSS
│   └── Write0/            # The app
│       ├── Write0App.swift        # DocumentGroup, menus and shortcuts
│       ├── DocumentView.swift     # Window layout, toolbar, status counter
│       ├── EditorView.swift       # NSTextView bridge, restyling, stats
│       ├── WriterTextView.swift   # Caret, typewriter, focus, lists, formatting
│       ├── Highlighter.swift      # Applies styling to the text storage
│       ├── PreviewView.swift      # WKWebView live preview
│       ├── Exporter.swift         # HTML / PDF / Print
│       └── SettingsView.swift     # Preferences window
├── Tests/Write0CoreTests/
├── Resources/             # Info.plist, logo.png (source for the app icon)
└── scripts/               # build-app.sh, make-icon.swift
```

## Notes

- The style rules in `StyleCheck.swift` are ported from the write0 web app's `constants.ts`.
- The preview escapes raw HTML in documents. It only links `http`, `https`, `mailto` and `tel` URLs and relative paths. Local images aren't shown in the preview yet.
- iA Writer's own Mono, Duo and Quattro fonts are open source (SIL OFL). Bundling them would be a natural next step. For now the app uses SF Mono, SF Pro and New York.

## License

MIT. See [LICENSE](LICENSE).
