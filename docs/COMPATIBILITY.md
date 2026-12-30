# App compatibility

Tabbit reads and writes text fields through the macOS Accessibility API. How well that works depends on how an app
draws its text, so Tabbit sorts every app into one of three **families**:

- **native**: AppKit, SwiftUI, Mac Catalyst and most other apps. Text is read and written directly.
- **electron**: apps with Chromium built in (Electron, Microsoft's Edge WebView2, the Chromium Embedded Framework).
  Tabbit switches their accessibility on first, and their edits land a moment later.
- **chromiumBrowser**: Chrome and browsers built on Chromium. Like electron, plus Tabbit reads the page's address
  so blocked websites work.

Safari and Firefox are in the native family; Tabbit knows them as browsers by their bundle ID.

### Where the caret is in a web editor

Chromium counts the text of a rich editor in two ways: the whole text has a line break between two paragraphs, the caret's
position leaves it out. Read together, the caret is one character further back with every paragraph. Tabbit asks for the
text up to the caret as well and finds the real place from that (`WebTextPosition`). Editors with more than 20,000
characters are read around the caret only, and there the breaks between paragraphs are missing from what the model sees.

In the "Not working here?" report, **Caret in text** says how far off the app's position was. **Last try** says how the last
suggestion in that app ended, e.g. `the typed text did not show up in the field`. **Speed** says how long suggestions took
from the key to the grey text in the last 50 tries in that app, **Speed by step** where that time went:

| Step | Meaning |
|---|---|
| `app shows the key` | From the key until the app's text had it, with Tabbit's own short wait. |
| `field read` | One look at the text and the caret. High numbers: the app is slow to answer. Over 60 ms, suggestions come only after a short pause, see below. |
| `context` | Waiting for the window, page and clipboard text the model also reads. |
| `model` | From when the text and the context are known to the model's first words. Often shorter than the model takes: it already starts when an early look shows the key. |

Each pair is the time half of the tries stay within, then 95 of 100. `read again` counts tries where the app did not show
the key yet at the usual look, 25 ms after it; the early looks before that do not count. The times are kept in memory
only, and none for blocked apps and sites.

**Slow apps.** A key pressed while Tabbit reads the field waits until the read is done. In an app that takes longer than
60 ms for two reads in a row, Tabbit therefore reads only once you stop typing for 0.3 seconds. The price: there are no
suggestions while you type in such an app, only after that short pause, and a suggestion you type along with goes away
until you pause again. One quick read, a click or a switch to another app ends this. Below 60 ms nothing changes:
suggestions come while you type, and now and then a key waits for a read.

### When a web app gives no caret

Chromium's accessibility is one switch for the whole app, and any program can turn it off again (some window managers and
dictation tools do). Then the field still gives its text and selection, but every character's box is 0x0. Tabbit
switches it on once per app, and again when it sees that: at most every 5 seconds, less often when it does not help. It
takes Chromium 2 to 3 seconds to come back. Until then a short line, paragraph or field gets the bubble under it, and a tall
plain text box gets nothing.

An empty line in a rich editor has no caret box either, only one as wide as the line. The caret is then taken to be at its
start, or after the bullet when that is part of the line. On a centred or right-aligned empty line that is wrong until the
first letter: Chromium does not tell Mac apps how a line is aligned. Measured in Chrome 159, a left-aligned and a centred empty
line under the same centred title give the same answers, so the lines around it are no help either.

The **Caret lookups** line of the "Not working here?" report shows which it was:

| Report | Meaning |
|---|---|
| `marker 0x0 no height` | The app has the text but no boxes for it: its text accessibility is off. |
| `marker 600x18 too wide` | An empty line, or the caret is beside a mention or a picture. |
| `timed out`, `out of time` | The app was too slow to answer. |
| `off screen`, `outside field` | The caret is scrolled out of view. |

**Web accessibility** says how often the app was asked, when last, and its answers. Chrome's -25205 and -25208 are normal.

## Apps

Engine and family come from a read-only look at the apps installed on a test Mac (their `Contents/Frameworks` folder
and `Info.plist`). **checked** means tests prove the whole path for that kind of app; everything else is
**not yet checked** until someone runs the manual check below on it.

| App | Bundle ID | Engine | Tabbit family | Status |
|---|---|---|---|---|
| Slack | com.tinyspeck.slackmacgap | Electron | electron | not yet checked |
| Microsoft Teams | com.microsoft.teams2 | Edge WebView2 | electron | checked |
| Discord | com.hnc.Discord | Electron (no framework folder; found from Info.plist) | electron | not yet checked |
| WhatsApp | net.whatsapp.WhatsApp | Mac Catalyst | native | not yet checked |
| Notion | notion.id | Electron | electron | not yet checked |
| Obsidian | md.obsidian | Electron | electron | not yet checked |
| Figma | com.figma.Desktop | Electron | electron | not yet checked |
| Spotify | com.spotify.client | Chromium Embedded Framework | electron | not yet checked |
| Zoom | us.zoom.xos | AppKit (Chromium only in helper apps) | native | not yet checked |
| Outlook | com.microsoft.Outlook | AppKit (Microsoft Office) | native | not yet checked |
| Word | com.microsoft.Word | AppKit (Microsoft Office) | native | not yet checked |
| OneNote | com.microsoft.onenote.mac | AppKit, draws its own text | native (suggestions float under the line) | not yet checked |
| Mail | com.apple.mail | AppKit | native | not yet checked |
| Messages | com.apple.MobileSMS | Mac Catalyst | native | not yet checked |
| Notes | com.apple.Notes | AppKit | native | not yet checked |
| TextEdit | com.apple.TextEdit | AppKit | native | checked |
| Things | com.culturedcode.ThingsMac | AppKit | native | not yet checked |
| Safari | com.apple.Safari | WebKit | native (known browser) | not yet checked |
| Chrome | com.google.Chrome | Chromium | chromiumBrowser | not yet checked |
| Helium | net.imput.helium | Chromium | chromiumBrowser | not yet checked |
| Gmail in a browser | the browser's | the browser's | the browser's; mail.google.com can be blocked as a site | not yet checked |
| VS Code | com.microsoft.VSCode | Electron | electron | not yet checked |
| JetBrains IDEs | com.jetbrains.* | Java (JetBrains Runtime) | native (caret read one character at a time) | not yet checked |
| Telegram | ru.keepcoder.Telegram, org.telegram.desktop | AppKit; Qt for Telegram Desktop | native | not yet checked (not installed) |
| Signal | org.whispersystems.signal-desktop | Electron | electron | not yet checked (not installed) |

Why the two checked rows count: TextEdit is the pretend app the engine tests type into (`EngineHarness`), and its
native family is tested. Teams is detected from `MSWebView2.framework` (tested) and has worked since the 0.2.1 fix.

## How the family is detected

`AppCatalog.family` decides once per running app (`RunningAppRegistry` caches it). A known Chromium browser by
bundle ID comes first. Then a Chromium engine in `Contents/Frameworks` (`Electron Framework`, `MSWebView2` or
`Chromium Embedded Framework`) makes it electron. Apps that ship Electron without that folder still give it away in
`Info.plist`: the `ElectronAsarIntegrity` key or the `AtomApplication` principal class also mean electron (this is
how Discord is found). Last, an app that declares the Chromium extension file type (`org.chromium.extension`) is a
Chromium browser, so new browsers built on Chromium work before anyone lists them. Everything else is native.

## VS Code: "Screen reader usage detected"

VS Code asks this, and shows **Screen Reader Optimized** in its status bar, when an app asks for accessibility that is
already on. Electron tells the page at the moment of the request whether a screen reader is there, but switches on two
seconds later: the first request says no, every later one yes. Reading `AXManualAccessibility` back does not help, it
stays false (seen in VS Code 1.151.1 on Electron 43).

So Tabbit asks each running Electron app once and remembers it across its own restarts (`AskedElectronApps`: process
number and start time, no names). An app that was too busy to answer is not remembered. If the app's text boxes go
missing later, it is asked again, but only on proof, because a code editor's hidden input can lack them while all is on:
the field had a text cursor before, the line it is in is laid out without boxes, or the first few pieces of text on the
page have none either (`AXElement.pageHasTextBoxes`). A plain text area on a page with no other text gives no such proof
after a restart of Tabbit; quitting and reopening the app helps there.

The question can still show when:

- another app (a dictation tool, a window manager) switched VS Code's accessibility on before Tabbit did
- Tabbit is updated from 0.5.0 or older, which did not remember yet, while VS Code is open: once

Answer **No** and VS Code keeps its normal editor. To never see it, set `editor.accessibilitySupport` to `off` in VS
Code's settings.

## Manual check (for Alex)

Do this in each app you want to mark as checked. Use a draft, a note to yourself or a search box, and never send
anything.

1. Open the app and click into a text field (a message box, a note, a document).
2. Type a few words, for example "Thanks for the quick reply, I".
3. Wait a moment: grey ghost text should appear right at the caret (or in a small bubble under the line).
4. Press **Tab**: one word is taken.
5. Press **`** (the key left of 1; "<" on Swiss German keyboards): the rest is taken.
6. Press **Esc** right after: the last accept is undone.
7. Select a sentence and press **Option-`**: the rewrite panel opens. Close it without replacing anything.
8. Clear the text you typed.

What to note:

- Did ghost text show? Was it at the caret, or in a bubble, or somewhere off?
- Did Tab, ` and Esc each do the right thing, with nothing typed twice or lost?
- Anything odd: a slow field, a jumpy caret, a suggestion in a password field (should never happen).

If something is off, use **Not working here?** from the Tabbit menu bar menu while you are still in that app. It
makes a short report (versions, the app's family, a few yes/no checks, how looking for the caret went, how the last suggestion ended and how fast the last ones were, never your text) that you can copy or
open as a GitHub issue. Then set the row's status above to "checked" or add what you saw.
