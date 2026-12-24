#!/usr/bin/env python3
"""(tv-full-screen) TV and AirPlay full screen (docs/EXTERNAL_DISPLAY.md): static checks of the
wiring in MadeiraApp.swift, GuestDisplay.swift, ContentView.swift, Library.swift and
SettingsPages.swift, and the TV-shaped monitor sizes ResolutionChoices.tvValue gives, worked
out here with the same arithmetic (ResolutionChoices.shape). No compiler needed."""
import math
import sys
from pathlib import Path

R = Path(__file__).resolve().parents[2]
app = R / 'app' / 'Madeira'
m = (app / 'MadeiraApp.swift').read_text()
g = (app / 'GuestDisplay.swift').read_text()
c = (app / 'ContentView.swift').read_text()
lib = (app / 'Library.swift').read_text()
sp = (app / 'SettingsPages.swift').read_text()
plist = (app / 'Info.plist').read_text()
fails = 0


def check(ok, what):
    global fails
    print(('ok   ' if ok else 'FAIL ') + what)
    fails += 0 if ok else 1


def body(text, header):
    p = text.index(header)
    a = text.index('{', p)
    n, b = 1, a + 1
    while n:
        n += (text[b] == '{') - (text[b] == '}')
        b += 1
    return text[p:b]


# The TV scene and its window.
ed = body(m, 'enum ExternalDisplay {')
check('static var enabled: Bool { MadeiraConfig.flag("MADEIRA_EXTERNAL_DISPLAY_FIX") }' in ed,
      'env.MADEIRA_EXTERNAL_DISPLAY_FIX still switches it all off (the catalog entry is unchanged)')
check(m.index('KillList.apply()') < m.index('ExternalDisplay.watch()'), 'KillList.apply() still runs before ExternalDisplay.watch()')
check('UIWindowSceneSessionRoleExternalDisplayNonInteractive' in plist and 'ExternalDisplaySceneDelegate' in plist,
      'Info.plist still names the external-display scene delegate')
connect = body(ed, 'static func connect(_ scene: UIWindowScene)')
check('w.isHidden = true' in connect and 'update(reason: "connected")' in connect,
      'a connected TV starts hidden (mirroring) and update() decides')
update = body(ed, 'static func update(reason: String)')
check('w.isHidden = false' in update and 'w.isHidden = true' in update and 'moveToPhone' in update,
      'update() shows the TV window for a game and hides it (mirroring) otherwise')
wants = body(ed, 'static var wantsGameOnTV: Bool')
check('Prefs.fullScreen' in wants and 'sessionOnPhone' in wants and 'library.current != nil' in wants and '!library.enabled' in wants,
      'the game goes on the TV only while one plays (or in the developer interface), with TV play on')
watch = body(ed, 'private static func watchSessions()')
check('LibraryModel.shared.$current' in watch and 'receive(on: DispatchQueue.main)' in watch,
      'games starting and ending move the picture (LibraryModel.current, on the main queue)')
check('sessionOnPhone = false' in watch, 'a new game starts on the TV again')
layout = body(ed, 'static func layoutTV()')
check('GameSurfaceLayout.rect(' in layout and 'mode: tvMode' in layout and 'drawableAspect()' in layout,
      'the TV lays the game out with GameSurfaceLayout and the TV picture mode')
check('winios_compositor_set_host(Unmanaged.passUnretained(view).toOpaque(), 1)' in layout,
      'desktop and Dock sessions draw on the TV through the winios compositor')
check('winios_compositor_set_host(Unmanaged.passUnretained(phone).toOpaque(), 0)' in body(ed, 'private static func moveToPhone('),
      'and back on the phone')
check('"setEnabled:"' in ed and 'registerSceneAccessory' in ed, 'iOS 27: the scene accessory is registered and enabled where it can be')
check('tvLock.lock()' in ed and 'nonisolated(unsafe) private static var tvScreenValue' in ed,
      'the TV size the launch worker reads is behind a lock')
check('ResolutionChoices.tvTarget = { launchTarget() }' in body(ed, 'static func watch()'), 'watch() connects the TV size to the Resolution')
check('view.clipsToBounds = true' in body(m, 'final class ExternalDisplayController'), 'Fill is cropped at the TV edges')
check('isUserInteractionEnabled = false' in body(m, 'final class TVBackdropView'), "the phone's backdrop takes no touches")
prefs = body(ed, 'enum Prefs {')
for key in ('madeira.tv.fullScreen', 'madeira.tv.resolution', 'madeira.tv.scaling', 'madeira.tv.edgeToEdge'):
    check(f'"{key}"' in prefs, f'setting {key}')
check('as? Bool ?? true' in prefs, 'games full screen on the TV is on by default')

# The TV-shaped monitor.
eff = body(g, 'static func effective(_ own: String) -> String')
check('if own == defaultValue, let tv = tvValue() { return tv }' in eff, "only a game on the default Resolution follows the TV")
check('nonisolated(unsafe) static var tvTarget' in g and '= { nil }' in g, 'without a TV (and in host builds) nothing changes')
check('ResolutionChoices.tvValue()' in c, 'the Madeira Dock desktop takes the TV shape too')

# ContentView: re-layout on the TV, backdrop follows the live view.
check('if !ExternalDisplay.active { host.frame = convert(r, to: w) } else { ExternalDisplay.layoutTV() }' in c,
      'phone layout triggers re-lay the game out on the TV')
check('ExternalDisplay.placeBackdrop()' in body(c, 'override func didMoveToWindow()'), 'the backdrop follows a new game view')

# UI.
check('TVDisplaySection()' in sp and 'struct TVDisplaySection: View' in sp, 'Settings › Display and Graphics › TV and AirPlay')
hud = body(lib, 'struct LibraryHUD: View')
check('ExternalDisplayState.shared' in hud and 'tv.sessionOnPhone' in hud, 'the in-game menu sends the game to the phone and back')
check((R / 'docs' / 'EXTERNAL_DISPLAY.md').exists(), 'docs/EXTERNAL_DISPLAY.md')


# ResolutionChoices.shape and tvValue, in Python. Swift's rounded() takes halves away from
# zero; Python's round() takes them to even, so it is not used.
def rounded(x):
    return int(math.floor(x + 0.5)) if x >= 0 else -int(math.floor(-x + 0.5))


def shape(points, pixels):
    a = points[0] / points[1]
    h = rounded((pixels / a) ** 0.5 / 8) * 8
    return rounded(h * a / 8) * 8, h


def tv_value(points, tv_pixels, budget):
    w, h = shape(points, budget)
    tw, th = tv_pixels
    if tw > 0 and th > 0 and w * h > tw * th:
        w, h = tw // 8 * 8, th // 8 * 8
    if not (640 <= w <= 3840 and 360 <= h <= 2160):
        return None
    return f'{w}x{h}'


cases = [
    ((1920, 1080), (1920, 1080), 1280 * 720, '1280x720', '1080p TV, 720p choice'),
    ((1920, 1080), (1920, 1080), 1920 * 1080, '1920x1080', '1080p TV, 1080p choice'),
    ((1920, 1080), (3840, 2160), 1600 * 900, '1608x904', '4K TV (1080p points), 900p choice (900 is no multiple of 8)'),
    ((1280, 720), (1280, 720), 1920 * 1080, '1280x720', '720p TV caps a 1080p choice'),
    ((1024, 768), (1024, 768), 1280 * 720, '1024x768', '4:3 projector'),
    ((2560, 1080), (2560, 1080), 1280 * 720, '1480x624', '21:9 monitor'),
]
for points, px, budget, want, what in cases:
    got = tv_value(points, px, budget)
    check(got == want, f'TV monitor {what}: {got} (want {want})')

sys.exit(1 if fails else 0)
