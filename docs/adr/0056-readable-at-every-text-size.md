# 56. Readable at every text size, and by ear

**Status:** accepted

Drawn at the largest text size in Settings, the app cut most names to three letters, broke labels in the middle of a word and drew symbols over text. VoiceOver read a passed check as "Selected" and an unknown one as "Remove", the system's names for those symbols. The Themes ignored Increase Contrast.

- **At the accessibility text sizes a row becomes a column** (`Beside`), its text takes as many lines as it needs (`oneLine`), and symbols stop growing at the largest ordinary size (`symbolSize`). The Hop Trace becomes a list, since six columns can't fit.
- **The picture tube's bend is off at those sizes** (ADR 0048). A view with a layer effect, even one switched off, came out empty once the Verdict's steps made it about 2,700 points tall. That is a guess at the limit from our screenshots; Apple documents none.
- **Below those sizes nothing moves**, except that the Path's graph gives way to a long name on a narrow screen, as on a closed iPhone Duo.
- **VoiceOver gets words**: OK, Warning, Problem, Not known. A hop is one sentence, since "9" or "17" alone says nothing.
- **With Increase Contrast on, text and lines are moved to 4.5:1** against the card and the page (`Contrast`), in any Theme, the person's own included. Apple [asks for that](https://developer.apple.com/design/human-interface-guidelines/accessibility) where the ordinary colors have less, as the light Theme's green and orange do for small text.
- **What a tap copies is at least 28 points tall**, Apple's least. The default of 44 would reach into the next line.
