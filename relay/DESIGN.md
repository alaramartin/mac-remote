# Mac Remote: design

The phone page and the overlay on the Mac share one look, taken from this Mac's screen saver: ribbed glass in peach, coral and maroon over a warm black. When something is on or filled, it shows that ribbed sweep. Everything else stays dark and quiet.

## Palette

| Name | Hex | Role |
|---|---|---|
| ground | #170F0F | page and overlay background, a warm black |
| tile | #231716 | sliders, tiles, inputs |
| track | #2B1C1B | empty part of the overlay's bar |
| ink | #EDE3DD | headings and numbers |
| ink-mid | #D6C4BE | labels |
| ink-soft | #9C8580 | status line, fine print |
| icon | #B9A29B | icons on tiles that are off |
| coral | #EE8A6C | sleep, focus rings, overlay icon |
| on-ink | #2A0B0D | text and icons on the ribbed fill |
| ribbed | peach #EFB194 to #E27A5C, #B8402F, maroon #8E2427, with fine light and dark vertical ribs every 7px | filled part of a slider, tiles that are on, the main button |
| led | #5BC46F | "online" only |

The page is always dark; it follows the screen saver, not the phone's light or dark setting.

## Type

SF Pro (`-apple-system`). Sizes: 26 (slider numbers), 24 (Mac name), 15 (slider labels, lists), 14 (status), 12.5 (tile labels). Numbers use tabular figures so they don't jitter while dragging. Labels are lowercase, as on Apple keyboards.

## Layout

```
MacBook Pro                      ● online  71%
[|||||||ribbed|||||||  brightness        62]
[|||||ribbed|||  volume              42][mute]
[||| keyboard                            20]
[   ◀◀   ] [   ▶ II   ] [   ▶▶   ]          media, icons only, slider height
[  output name  ] [   input name    ]       sound; a tap opens the device list below
[     wi-fi     ] [    bluetooth    ]       connections
[night shift] [dark] [screen saver] [screen off]   display
[keep awake] [low power] [lock] [sleep]            power
[ text on the Mac, countdown  [hold] ] [x]   while it's up
[ message for the Mac                ] [→]   message
Control Center shortcuts / sign out
```

Tile rows are grouped by what they do, with more space between groups than between tiles.

While the Mac has notifications on screen, a ribbed bar slides up pinned to the bottom of the phone: "dismiss Messages notification", or "dismiss 3 notifications". Tapping it slides them off the screen into Notification Center, where they stay, and the bar goes away. It floats over the page so nothing above it moves when it appears.

## Sound devices

The output and input tiles show the current device's name. Tapping one opens a list of rows under it (52px, tile color, 12px corners): the device name, and on the right what it is (built-in, bluetooth, USB) or "connect" for a paired Bluetooth device that isn't connected. The current device has the ribbed fill. While a Bluetooth device connects, the output tile reads "connecting to …".

## Overlay on the Mac

A dark card (ground color, 16px corners) in the top-right corner under the menu bar, 300px wide. It shows the icon in coral, the name, and the number or "on"/"off". Levels get a 12px bar with the ribbed fill. It appears when the phone changes something the screen can show, updates in place while a slider is dragged, and fades out about a second and a half after the last change.

## Message on the Mac

A text box on the phone, under the tiles, with a thin arrow key beside it as tall as the box. The arrow puts the text in a card in the middle of the Mac's screen: ground color, 32px corners, 60% of the screen's width and height. The text is ink, semibold, as large as fits (up to 120pt). A ribbed bar along the bottom empties over 4 seconds, then the card fades out.

While the card is up, the phone shows the same text above the box in a card of its own, with the countdown, a hold key (a hand) inside the card and a hide key (x) beside it. Both appear only while there's a message. While hold is pressed the card stays and the bar stays full; letting go fades it out. The phone renews the hold every second and the Mac drops it after 2.5 seconds without a renewal, so a lost connection can't leave the card up. The x, or a click on the card on the Mac, hides it at once.

While the card is up, the phone shows the same text above the text box, in a tile with the same ribbed countdown bar (full while held). It goes away when the Mac reports the card gone, so the phone and the Mac always agree.

## Signature detail

The ribbed fill. It's the only texture in the design and it always means "this is on" or "this much".

## Motion

Only in response to input: tiles shrink slightly while pressed, slider fills follow the finger, and the overlay fades in and out.
