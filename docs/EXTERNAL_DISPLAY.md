# TV and AirPlay: games full screen on an external display

When a TV or monitor is connected, by AirPlay (an Apple TV or an AirPlay TV)
or by cable (USB-C or Lightning to HDMI), a game plays alone on that screen,
full screen. This works the way the AirPlay full screen mode in
[ManicEmu](https://github.com/Manic-EMU/ManicEMU) does:

- **During a game** the picture is on the TV only. The phone keeps the touch
  controls, the game menu button and the performance overlay. Its own game
  area shows *Playing on the TV*, and touches there still reach the game as
  its pointer (Settings › Pointer: Absolute and Relative drag the pointer
  like a trackpad, Touch clicks where you touch). Controllers, keyboards and
  mice work as usual.
- **Outside games** the TV mirrors the phone, so the library shows on the TV
  too.
- **The picture fills the TV.** A game started while the TV is connected gets
  a virtual monitor in the TV's shape, for example 1280×720 on a 16:9 TV,
  instead of the phone's 19.5:9 shape, which left bars above and below the
  picture. A game that has its own Resolution in its Display settings keeps
  it.

## Settings

**Settings › Display and Graphics › TV and AirPlay**

| Setting | What it does |
|---|---|
| Games full screen on the TV | On (default): games play on the TV as above. Off: the TV only mirrors the phone. |
| TV resolution | The virtual monitor a game started with the TV connected gets: the TV's shape at about 720p (default, the same GPU cost as the phone's default), 900p or 1080p, never more pixels than the TV shows. *Same as on the phone* keeps the game's usual Resolution. |
| TV picture | How the picture is scaled on the TV: the game's own Aspect & scaling (default), or Fit, Fill, Stretch or Aspect for every game. |
| Edge to edge | Turns off iOS's overscan compensation, the black border iOS keeps for TVs that crop the edges of the picture. Turn it on if your TV shows the whole picture and you see a border. |

The in-game menu has a **Game on TV** tile (and a **TV** section on its
Display tab) while a TV is connected. It sends this game back to the phone
(the TV then mirrors the phone) or onto the TV again, and changes TV picture.

## Notes

- The TV shape is read when the game starts. A game started before the TV
  was connected keeps the phone's shape, shown with bars (or cropped or
  stretched, if TV picture is Fill or Stretch); start it again with the TV
  connected to fill the TV.
- AirPlay adds some delay. A cable has the least. Madeira logs what iOS
  reports about the connection (`[tv-lag]` lines in `madeira-log.txt`), and
  each step of TV play under `[tv-full-screen]`.
- On iOS 27, iOS offers the external-display scene only to apps that register
  for it. Madeira registers when it opens.
- `env.MADEIRA_EXTERNAL_DISPLAY_FIX = 0` in `madeira.cfg` turns all of this
  off: plain mirroring, as without an external-display scene.

## Code

`app/Madeira/MadeiraApp.swift` (`ExternalDisplay`, `ExternalDisplayState`,
`TVBackdropView`, `ExternalDisplayController`) owns the TV scene, moves the
game's Metal host view between the TV and the phone as games start and end,
and lays it out with `GameSurfaceLayout`. `ResolutionChoices.tvValue()` in
`app/Madeira/GuestDisplay.swift` gives the TV-shaped monitor size, which
`ResolutionChoices.effective()` uses for a game on the default Resolution
(and the Madeira Dock desktop). `tests/host/check-tv-full-screen.py` checks
that wiring.
