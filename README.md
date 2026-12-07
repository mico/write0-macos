# write0 for macOS

A native Mac version of [write0](https://write.omarbadri.dev/), built with SwiftUI and AppKit. Like [iA Writer](https://ia.net/writer), it edits plain Markdown files on disk and keeps the interface out of your way.

![write0 editing a Markdown document in dark mode](docs/screenshot.png)

## Features

- **Plain files.** Opens and saves `.md`, `.markdown` and `.txt` documents. At launch it reopens your last document (or starts a new one) instead of showing an Open panel. Autosave, Versions, Revert, tabs, iCloud Drive and Open Recent come from macOS.
- **Markdown styling in place.** Markup stays visible but fades back. Heading `#` markers hang in the left margin so the text lines up. Bold, italic, code, links and quotes take on their formatting as you type.
- **Focus Mode** (⌘D). Dims everything except the current sentence or paragraph and keeps that line centered. The highlight cross-fades as you move, and style-check marks outside it are hidden.
- **Typewriter Mode** (⌥⌘T). Keeps the line you're writing centered in the window.
- **Syntax Highlight** (⌥⌘S). Colors adjectives, nouns, adverbs, verbs and conjunctions using Apple's NaturalLanguage framework. You can turn each word class on or off in Settings.
- **Style Check** (⌥⌘K). Marks passive voice, weak verbs, adverbs, filler words, hidden verbs, complex words and clichés. Uses the same rules as the web app. Hover a mark to see why it was flagged.
- **Live preview** (⌘R). A side-by-side HTML preview that scrolls with the editor. Links open in your browser.
- **Export.** HTML (⇧⌘E), paginated A4 PDF (⌥⌘E) and Print (⌘P).
- **Full screen.** No title bar or toolbar, just the page. The word counter appears when the pointer reaches the bottom edge.
- **Writing comforts.** A centered column with adjustable line length, and text that grows with the window while keeping that length. The bundled iA Writer Duo (default), Mono and Quattro fonts, plus the system Sans and Serif. A blue caret as tall as the text that fades as it blinks, and chrome that fades while you type. Pressing Return continues a list, and Tab/⇧Tab nests list items. The Format menu has Markdown shortcuts: ⌘B, ⌘I, ⌘K, ⌘1–⌘6 and more.
- **Light and dark.** Follows the system appearance, or you can pick one in Settings.

## Download

Get the latest `write0-<version>-macos.zip` from [Releases](https://github.com/mico/write0-macos/releases/latest). It is a universal app (Apple Silicon and Intel) and needs macOS 15 or later.

1. Unzip it and drag `write0.app` into `/Applications`.
2. The app is ad-hoc signed and not notarized, so macOS blocks the first launch. Open it once, then click **Open Anyway** in **System Settings → Privacy & Security**. Or run this in Terminal:

   ```bash
   xattr -dr com.apple.quarantine /Applications/write0.app
   ```

## Build & run

Requires macOS 15 or later and Xcode 16 or later (Swift 6 toolchain).

```bash
scripts/build-app.sh --open
```

This builds a universal release binary and assembles an ad-hoc-signed `build/write0.app`. To install it, drag the app into `/Applications`.

To publish a release, bump `CFBundleShortVersionString` in `Resources/Info.plist`, then push a matching tag (for example `v0.2.0`). The Release workflow tests, builds and zips the app and attaches the zip to a new GitHub release.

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
│       ├── Fonts.swift            # Registers the bundled fonts, serves them to the preview
│       └── SettingsView.swift     # Preferences window
├── Tests/Write0CoreTests/
├── Resources/             # Info.plist, logo.png (app icon source), Fonts/ (iA Writer fonts)
└── scripts/               # build-app.sh, make-icon.swift
```

## Notes

- The style rules in `StyleCheck.swift` are ported from the write0 web app's `constants.ts`.
- The preview escapes raw HTML in documents. It only links `http`, `https`, `mailto` and `tel` URLs and relative paths. Local images aren't shown in the preview yet.
- iA Writer's own Mono, Duo and Quattro fonts are open source (SIL OFL). Bundling them would be a natural next step. For now the app uses SF Mono, SF Pro and New York.

## Fonts

`Resources/Fonts` contains the static iA Writer Duo, Mono and Quattro fonts from [iaolo/iA-Fonts](https://github.com/iaolo/iA-Fonts), © Information Architects Inc., based on IBM Plex. They are licensed under the SIL Open Font License 1.1 (see `Resources/Fonts/LICENSE-iA-Fonts.md`).

## License

MIT. See [LICENSE](LICENSE).
