# Mac Remote: design

The phone page is the top deck of the MacBook: black keycaps on an aluminium ground. It's a remote for one particular laptop, so it looks like that laptop.

## Palette

| Name | Light (silver) | Dark (space gray) | Role |
|---|---|---|---|
| deck | #D7D9DC | #2C2D30 | page ground, the aluminium |
| recess | #C8CACE | #232427 | sliders sit in it like the trackpad |
| cap | #1D1D1F | #111113 | keycaps |
| legend | #9A9A9E | #8A8A8F | key symbols and labels when off |
| lit | #FFF6E0 | #FFF6E0 | legend of a key that is on, like a backlit key |
| ink | #1D1D1F | #E8E8EA | text on the deck |
| led | #34C759 | #34C759 | "online" only, the camera light green |
| fault | #B3261E | #FF8A80 | error line |

Light or dark follows the phone's setting.

## Type

SF Pro (`-apple-system`), because it's the face printed on the Mac's keycaps. Sizes: 28 (Mac name), 17 (status, controls), 13 (key labels), 11 (fine print). Key labels are lowercase, as on Apple keyboards ("lock", "sleep").

## Layout

```
MacBook Pro            online
100%, charging
[=====brightness======------]   (recessed strip, drag anywhere)
[=====volume====---------][mute]
[==keyboard light==---------]
[lock] [screen off] [sleep]          keycaps
[prev] [play/pause] [next]
[wi-fi] [bluetooth] [night shift] [dark]
[low power] [keep awake]
Shortcuts tokens / sign out          plain links at the bottom
```

## Signature detail

Keys that are on light their legend warm white with a faint glow, the way a backlit key does in the dark. Nothing else on the page glows.

## Motion

Only in response to touch: a keycap moves down 1px while pressed, and a slider's fill follows the finger.
