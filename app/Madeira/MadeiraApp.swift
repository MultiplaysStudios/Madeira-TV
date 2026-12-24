import AVFoundation
import Combine
import Foundation
import SwiftUI

/// Runs SwiftUI's own App.main(). A generic function, so it calls the App extension's
/// implementation and not MadeiraApp.main() below.
@MainActor private func runDefaultAppMain<T: App>(_ app: T.Type) { T.main() }

@main
struct MadeiraApp: App {
    /// [main-stack-move] first thing in the process: with `main-stack-move = 1` in madeira.cfg the
    /// main thread continues on a stack below the executable window and the old stack is freed
    /// (JITAllocator.c), so a fixed-base program over ~730 MB (Civilization VII) can load. Off
    /// otherwise: this is then exactly SwiftUI's own main().
    @MainActor static func main() {
        if madeira_main_stack_move_wanted() != 0 {
            _ = madeira_run_on_new_stack { MainActor.assumeIsolated { runDefaultAppMain(MadeiraApp.self) } }
        }
        runDefaultAppMain(MadeiraApp.self)
    }

    @UIApplicationDelegateAdaptor(MadeiraAppDelegate.self) private var appDelegate

    init() {
        // (kill-list) switches the team turned off for this build, from the signed kept file; before anything reads a switch.
        KillList.apply()
        // (test-defaults) internal test builds (Info.plist MadeiraTestBuild = 1): queued fixes start ON, at the lowest
        // priority (after the kill list; any config line wins). Public builds: nothing. TestDefaults.swift.
        TestDefaults.apply()
        // (job N, part B) one [fixes] line: this build's fix switches, how many on and which off.
        TestDefaults.logFixes()
        // [big-map] log only: mappings of 64 MB or more at app start (env.MADEIRA_BIG_MAP = 0 = off); compare with the pool request.
        StikJITHelper.logBigMappings("app start")
        // (dock-eac-offline-2) the Dock "Steam starts" default for Easy Anti-Cheat games; off: env.MADEIRA_DOCK_START_EAC_OFFLINE = 0.
        DockStartProgram.eacOfflineEnabled = { MadeiraConfig.flag("MADEIRA_DOCK_START_EAC_OFFLINE") }
        // (dock-eac-entry-1) Halo MCC: Dock asks Steam for the game's own no-EAC launch entry; off: env.MADEIRA_DOCK_EAC_ENTRY = 0.
        DockStartProgram.eacEntryEnabled = { MadeiraConfig.flag("MADEIRA_DOCK_EAC_ENTRY") }
        // (stock-apple-stage3) Its log line, and a new install's Library defaults (never over a set value).
        StockApple.stage3Start()
        // [main-stack-move] crash guard (JITAllocator.c): still alive a few seconds after opening, so the
        // next start may move the stack again. Logs what the move did when it was asked for.
        let msmNote = String(cString: madeira_stack_move_note())
        if msmNote != "off" { LogStore.shared.log("[main-stack-move] \(msmNote)", level: msmNote.hasPrefix("moved") ? .success : .error) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { madeira_stack_move_survived() }
        // A TV or AirPlay screen: watch its scene directly (MadeiraApp.swift ExternalDisplay).
        ExternalDisplay.watch()
        // Opt-in iPhone pointer experiments (PhonePointer.m): before any scene exists.
        madeira_phone_pointer_setup()
        // madeira-bcd: the Metal Performance HUD's performance insights (the
        // notes that stack up left of its panel: shader compiles, similar render
        // passes, blit encoders) cover the game. Off unless madeira.cfg says
        // env.MTL_HUD_INSIGHTS_ENABLED = 1, which is exported later and wins.
        setenv("MTL_HUD_INSIGHTS_ENABLED", "0", 0)
        // Host pads as Windows.Gaming.Input gamepads (upstream's opt-in provider, willfaust/wine #40):
        // on by default here; madeira.cfg env.MADEIRA_WGI_HOST_PADS = 0 is exported later and wins.
        setenv("MADEIRA_WGI_HOST_PADS", "1", 0)
        // ml1172: read the screen on the main thread; library entries, whose
        // default Resolution comes from it, are also made on other threads.
        _ = ResolutionChoices.screen
        // A sign-in an installer left goes into the Keychain before anything else runs
        // (SigningRefresh.swift), only while the refresh is switched on.
        if SigningRefresh.enabled { SigningAccountStore.takeIn() }
        // Use one profile before Wine or Steam Cloud reads the prefix.
        ProfileUnification.run()
        // Games and downloads keep going when Madeira leaves the screen (BackgroundRun.swift).
        BackgroundRun.shared.start()
        // Read the cached library before the first grid page is built.
        if LibraryGridArm.enabled, SteamOwnedLibrary.enabled { SteamOwnedLibrary.shared.start() }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .background(InteractionFrameRateInstaller())   // touch frame-rate request (New library grid)
                .modifier(ClaimGamepadEvents())
                .modifier(FoldableFillsWindow())   // iPhone Duo: no dead column beside the library
                .onAppear {
                    // external-launch-async: never on the main thread (0x8BADF00D with a drive plugged in, 0.2.182).
                    if ExternalDrives.launchAsync { ExternalDrives.mountAllAtLaunch() } else { ExternalDrives.shared.mountAll() }
                    GamepadInput.shared.start()
                    HardwareInput.shared.start()
                    JITNetworkShortcut.shared.restoreLeftover()   // also starts its network path monitor
                    WineGeckoModel.shared.installAutomatically()  // on Wi-Fi, so Wine never asks (WineGecko.swift)
                    RuntimesAuto.start()                          // (runtimes-auto) missing game parts, OFF unless env.MADEIRA_RUNTIMES_AUTO = 1 (VCRedist.swift)
                    AchievementWatcher.shared.start()             // unlock banners from Steam's stats files (SteamAchievements.swift)
                    ClaudeHelp.install()                          // the fixes guide beside madeira-log.txt (ClaudeHelp.swift)
                    LogTrail.install()                            // presses, focus, screens, taps, start steps (LogTrail.swift)
                    LogOutbox.shared.start()                      // (log-outbox) saved logs go out until the server has them
                    CrashReports.start()                          // crashes, freezes and own errors go to the team (CrashReports.swift)
                    GetHelpUpload.resendLate()                    // (late-zip) Get Help zips Madeira closed before sending (GetHelpView.swift)
                    SharedConfigs.refresh()                       // (shared-configs) approved settings from other players (SharedConfigs.swift)
                    RemoteRecs.refresh()                          // (remote-recs) newest game lists from the Get Help server (RemoteRecs.swift)
                    RemoteRunStatus.refresh()                     // (remote-run-status) newest "Will it run?" ratings (RemoteRunStatus.swift)
                    KillList.refresh()                            // (kill-list) newest signed list of switches to keep off (KillList.swift)
                    IPadTestHooks.exportAtStart()                 // (ipad-test-hooks) iPad test build only (SavesAndShortcuts.swift)
                }
                // madeira://jit-network/... (the Madeira JIT shortcut returning, JITNetwork.swift),
                // else a shared game setup (a .madeirasetup file or madeira://setup?d=..., GameSetupShare.swift),
                // else madeira://play?exe=... (Home Screen shortcuts, SavesAndShortcuts.swift).
                .onOpenURL { url in
                    if IPadTestHooks.handle(url) { return }   // (ipad-test-hooks) iPad test build only
                    if JITNetworkShortcut.shared.handle(url) || GameSetupInbox.shared.handle(url) { return }
                    ShortcutRouter.shared.handle(url)
                }
        }
    }
}

/// iPhone Duo (iPhone19,4), unfolded: iOS reports an 84 pt safe-area column on the
/// right of the window. ContentView stopped at it, so the column lay outside the
/// view that claims game-controller events (ClaimGamepadEvents) and taps and the
/// pad did nothing in the library there. The whole window is given to the app on
/// that model, as upstream Madeira does (willfaust/Madeira pull request 624 by
/// Lee Simpson; this is that modifier). Every other model is left exactly as it
/// was. env.MADEIRA_DUO_FILL_WINDOW=0 in madeira.cfg turns it off.
struct FoldableFillsWindow: ViewModifier {
    static let models: Set<String> = ["iPhone19,4"]
    static let active: Bool = {
        guard MadeiraConfig.flag("MADEIRA_DUO_FILL_WINDOW") else { return false }
        let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"]
        return models.contains(simulated ?? DeviceDiagnostics.machine())
    }()

    func body(content: Content) -> some View {
        if Self.active { content.ignoresSafeArea() } else { content }
    }
}

// MARK: External display (AirPlay, HDMI / USB-C)

/// Without an external-display scene iOS only mirrors the phone, and the game's
/// presenting layer (MetalHostView, a window-level CAMetalLayer view) did not
/// come through mirroring: the TV stayed black or the game did not fill it.
/// `env.MADEIRA_EXTERNAL_DISPLAY_FIX = 0` (madeira.cfg or the environment) goes
/// back to plain mirroring. On by default.
enum ExternalDisplay {
    static var enabled: Bool { MadeiraConfig.flag("MADEIRA_EXTERNAL_DISPLAY_FIX") }
    /// A second screen holds the game's view; the phone's layout must leave it be.
    @MainActor static var active = false
    @MainActor private static var window: UIWindow?

    // (tv-full-screen) TV play in the manner of ManicEmu's AirPlay full screen mode:
    //   - while a game plays, its picture is alone on the TV, full screen; the phone keeps the
    //     touch controls and the game menu, and touches on it move the game's pointer;
    //   - a game started while a TV is connected gets a virtual monitor of the TV's shape
    //     (ResolutionChoices.tvValue), so a 16:9 TV is filled instead of showing the phone's
    //     19.5:9 picture with bars above and below;
    //   - outside a game the TV window is hidden and iOS mirrors the phone, so the library
    //     shows on the TV too;
    //   - Settings › Display and Graphics › TV and AirPlay (TVDisplaySection) turns it off,
    //     picks the TV resolution and how the picture is scaled; the in-game menu sends one
    //     session's game back to the phone.
    // env.MADEIRA_EXTERNAL_DISPLAY_FIX = 0 still turns all of it off (plain mirroring).

    /// The user's TV choices, in UserDefaults. Read from any thread: the launch worker
    /// sizes the virtual monitor from them (ResolutionChoices.tvValue).
    enum Prefs {
        static let fullScreenKey = "madeira.tv.fullScreen"
        static let resolutionKey = "madeira.tv.resolution"
        static let scalingKey = "madeira.tv.scaling"
        static let edgeToEdgeKey = "madeira.tv.edgeToEdge"

        struct Choice: Hashable { let value: String; let label: String }
        /// TV resolution: the TV's shape at about these many pixels, or the phone's Resolution.
        static let resolutions: [Choice] = [
            Choice(value: "tv720", label: "TV shape · 720p"),
            Choice(value: "tv900", label: "TV shape · 900p"),
            Choice(value: "tv1080", label: "TV shape · 1080p"),
            Choice(value: "phone", label: "Same as on the phone"),
        ]
        /// TV picture: the game's own Aspect & scaling, or one mode for every game on the TV.
        static let scalings: [Choice] = [Choice(value: "game", label: "Game's Aspect & scaling")]
            + DisplayMode.allCases.map { Choice(value: $0.rawValue, label: $0.label) }

        /// Games play on the TV, full screen. On by default.
        static var fullScreen: Bool { UserDefaults.standard.object(forKey: fullScreenKey) as? Bool ?? true }
        static var resolution: String {
            let v = UserDefaults.standard.string(forKey: resolutionKey) ?? ""
            return resolutions.contains { $0.value == v } ? v : "tv720"
        }
        static var scaling: String {
            let v = UserDefaults.standard.string(forKey: scalingKey) ?? ""
            return scalings.contains { $0.value == v } ? v : "game"
        }
        /// No overscan border: iOS's own TV overscan compensation off.
        static var edgeToEdge: Bool { UserDefaults.standard.bool(forKey: edgeToEdgeKey) }
        /// Pixels of a TV resolution choice; nil for "Same as on the phone".
        static func pixels(_ choice: String) -> Int? {
            switch choice {
            case "phone": return nil
            case "tv900": return 1600 * 900
            case "tv1080": return 1920 * 1080
            default: return 1280 * 720
            }
        }
    }

    /// The connected TV in landscape (points give its shape, pixels its mode), published on
    /// the main thread when its scene connects or resizes and read by the launch worker.
    private static let tvLock = NSLock()
    nonisolated(unsafe) private static var tvScreenValue: ResolutionChoices.Screen?
    static var tvScreen: ResolutionChoices.Screen? {
        tvLock.lock(); defer { tvLock.unlock() }
        return tvScreenValue
    }
    private static func setTVScreen(_ s: ResolutionChoices.Screen?) {
        tvLock.lock(); tvScreenValue = s; tvLock.unlock()
    }

    /// The TV a game started now will play on and the chosen TV resolution's pixels, for its
    /// virtual monitor (ResolutionChoices.tvTarget): nil when no TV is connected, TV play is
    /// off or the TV resolution is "Same as on the phone". Any thread.
    static func launchTarget() -> (screen: ResolutionChoices.Screen, pixels: Int)? {
        guard enabled, Prefs.fullScreen, let pixels = Prefs.pixels(Prefs.resolution), let s = tvScreen else { return nil }
        return (s, pixels)
    }

    @MainActor private static weak var tvScene: UIWindowScene?
    @MainActor private static var originalOverscan: UIScreen.OverscanCompensation?
    @MainActor private static var sessionWatch: AnyCancellable?
    @MainActor private static var lastSession: UUID?
    /// The phone's game area while the picture is on the TV (TVBackdropView).
    @MainActor private static var backdrop: TVBackdropView?

    /// Scene notices reach us whether or not iOS used ExternalDisplaySceneDelegate,
    /// and a scene-based app never gets applicationDidBecomeActive.
    static func watch() {
        guard enabled else { return }
        // (tv-full-screen) A game started while a TV is connected gets a TV-shaped monitor.
        ResolutionChoices.tvTarget = { launchTarget() }
        let nc = NotificationCenter.default
        nc.addObserver(forName: UIScreen.didConnectNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { LogStore.shared.log("[display] screen plugged in: screens \(UIScreen.screens.count), scenes \(UIApplication.shared.connectedScenes.map { $0.session.role.rawValue })") }
        }
        nc.addObserver(forName: UIScene.willConnectNotification, object: nil, queue: .main) { n in
            MainActor.assumeIsolated {
                guard let ws = n.object as? UIWindowScene, ws.session.role == .windowExternalDisplayNonInteractive else { return }
                LogStore.shared.log("[display] external scene notice: connecting")
                connect(ws)
            }
        }
        nc.addObserver(forName: UIScene.didActivateNotification, object: nil, queue: .main) { n in
            MainActor.assumeIsolated {
                adoptExisting()
                if let ws = n.object as? UIWindowScene, ws.session.role == .windowApplication { registerAccessory(in: ws) }
            }
        }
        nc.addObserver(forName: UIScene.didDisconnectNotification, object: nil, queue: .main) { n in
            MainActor.assumeIsolated {
                guard let ws = n.object as? UIWindowScene, ws.session.role == .windowExternalDisplayNonInteractive else { return }
                disconnect()
            }
        }
    }

    /// iOS 27 offers the external-display scene only to an app that registered a scene
    /// accessory on a presented view controller (the Info.plist manifest and
    /// configurationForConnecting no longer trigger it). The registration must stay alive.
    @MainActor private static var registration: AnyObject?

    @MainActor static func registerAccessory(in scene: UIWindowScene) {
        guard enabled, registration == nil else { return }
        guard #available(iOS 27.0, *) else {
            LogStore.shared.log("[display] TV accessory not registered: iOS below 27")
            return
        }
        guard let vc = scene.keyWindow?.rootViewController else {
            LogStore.shared.log("[display] TV accessory not registered: no root view controller yet")
            return
        }
        let cfg = UISceneConfiguration(name: "External Display", sessionRole: .windowExternalDisplayNonInteractive)
        cfg.delegateClass = ExternalDisplaySceneDelegate.self
        let made: AnyObject? = vc.registerSceneAccessory(UISceneAccessory.externalNonInteractive(sceneConfiguration: cfg))
        // (tv-full-screen) ManicEmu enables its registration explicitly; do the same where the
        // registration answers to it (checked at run time, so nothing changes where it does not).
        if let object = made as? NSObject, object.responds(to: NSSelectorFromString("setEnabled:")) {
            object.setValue(true, forKey: "enabled")
        }
        registration = made
        LogStore.shared.log("[display] TV accessory registered (iOS 27)")
    }

    /// An external-display scene that connected before the delegate handled it.
    @MainActor static func adoptExisting() {
        guard enabled, window == nil else { return }
        let found = UIApplication.shared.connectedScenes.first { $0.session.role == .windowExternalDisplayNonInteractive }
        LogStore.shared.log("[display] scenes at activation: \(UIApplication.shared.connectedScenes.count), external: \(found == nil ? "none" : "yes")")
        if let ws = found as? UIWindowScene { connect(ws) }
    }

    @MainActor static func connect(_ scene: UIWindowScene) {
        guard window == nil else { return }
        let w = UIWindow(windowScene: scene)
        w.backgroundColor = .black
        w.rootViewController = ExternalDisplayController()
        // Hidden until a game plays (update): a hidden window leaves the TV mirroring the phone.
        w.isHidden = true
        window = w
        tvScene = scene
        originalOverscan = scene.screen.overscanCompensation
        ExternalDisplayState.shared.connected = true
        publishScreen(scene)
        watchSessions()
        LogStore.shared.log("[display] external screen connected \(Int(scene.screen.bounds.width))x\(Int(scene.screen.bounds.height))")
        update(reason: "connected")
        logLatencyFacts(scene, why: "connected")
        // Again once the game view has been laid out there and sound has settled on its output.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak scene] in
            MainActor.assumeIsolated {
                guard window != nil, let scene else { return }
                logLatencyFacts(scene, why: "5 s later")
            }
        }
    }

    /// The TV's size for the next game's virtual monitor and for Settings.
    @MainActor static func publishScreen(_ scene: UIWindowScene) {
        let b = scene.screen.bounds
        let scale = scene.screen.scale
        let mode = scene.screen.currentMode?.size ?? CGSize(width: b.width * scale, height: b.height * scale)
        let s = ResolutionChoices.Screen(points: CGSize(width: max(b.width, b.height), height: min(b.width, b.height)),
                                         pixels: CGSize(width: max(mode.width, mode.height), height: min(mode.width, mode.height)))
        guard s.points.width > 0, s.points.height > 0 else { return }
        if tvScreen?.points != s.points || tvScreen?.pixels != s.pixels {
            setTVScreen(s)
            ExternalDisplayState.shared.tvSize = s.pixels
            LogStore.shared.log("[tv-full-screen] TV \(Int(s.points.width))x\(Int(s.points.height)) points, \(Int(s.pixels.width))x\(Int(s.pixels.height)) pixels; next game's monitor: \(ResolutionChoices.tvValue() ?? "the game's own Resolution")")
        }
    }

    /// Games start and end (LibraryModel.current): the picture goes to the TV and back.
    @MainActor private static func watchSessions() {
        guard sessionWatch == nil else { return }
        sessionWatch = LibraryModel.shared.$current
            .receive(on: DispatchQueue.main)
            .sink { id in
                MainActor.assumeIsolated {
                    if let id, id != lastSession { ExternalDisplayState.shared.sessionOnPhone = false }
                    lastSession = id
                    update(reason: id == nil ? "game ended" : "game started")
                }
            }
    }

    /// A game plays (or the developer interface is in use, which has no library between
    /// sessions), TV play is on and this session was not sent back to the phone.
    @MainActor static var wantsGameOnTV: Bool {
        let library = LibraryModel.shared
        let state = ExternalDisplayState.shared
        return Prefs.fullScreen && !state.sessionOnPhone && (!library.enabled || library.current != nil)
    }

    /// Puts the game's picture where it belongs now. Idempotent; main thread.
    @MainActor static func update(reason: String) {
        guard let w = window else { return }
        applyOverscan()
        if wantsGameOnTV {
            w.isHidden = false
            if !active {
                active = true
                LogStore.shared.log("[tv-full-screen] game view on the TV (\(reason)), picture: \(Prefs.scaling)")
                // A game that started before the TV keeps the phone's monitor shape: bars, unless the
                // TV picture is Fill or Stretch. Starting it again with the TV connected fills the TV.
                var gw: Int32 = 0, gh: Int32 = 0
                winios_screen_size(&gw, &gh)
                if let tv = tvScreen, gw > 0, gh > 0, tv.points.height > 0,
                   abs(Double(gw) / Double(gh) / Double(tv.points.width / tv.points.height) - 1) > 0.02 {
                    LogStore.shared.log("[tv-full-screen] the game's monitor is \(gw)x\(gh), not the TV's shape: it started before the TV, or has its own Resolution")
                }
            }
            layoutTV()
            placeBackdrop()
        } else {
            if active { moveToPhone(reason: reason) }
            // The TV shows the phone (the library, or a game sent back to the phone).
            w.isHidden = true
        }
        ExternalDisplayState.shared.gameOnTV = active
    }

    /// Settings or the in-game menu changed a TV choice.
    static func settingsChanged() {
        let run = { MainActor.assumeIsolated { update(reason: "settings"); MetalBackedView.refreshDisplayMode(reason: "tv-settings") } }
        if Thread.isMainThread { run() } else { DispatchQueue.main.async { run() } }
    }

    @MainActor private static func applyOverscan() {
        guard let screen = tvScene?.screen, let original = originalOverscan else { return }
        let want: UIScreen.OverscanCompensation = Prefs.edgeToEdge ? .none : original
        if screen.overscanCompensation != want { screen.overscanCompensation = want }
    }

    /// The TV's Aspect & scaling: its own choice, else the game's (LibraryModel.displayMode).
    @MainActor static var tvMode: DisplayMode {
        if let mode = DisplayMode(rawValue: Prefs.scaling) { return mode }
        let library = LibraryModel.shared
        return library.current != nil ? library.displayMode : .fit
    }

    /// Lays the game's view out on the TV. Called by the TV's controller on its layout passes
    /// and by MetalBackedView whenever the phone would have re-laid it out (a mode change, a
    /// new drawable size, the in-game Aspect & scaling picker).
    @MainActor static func layoutTV() {
        guard active, let view = window?.rootViewController?.view else { return }
        let host = MetalHostView.shared
        if host.superview !== view { host.removeFromSuperview(); view.addSubview(host) }
        let target = MetalBackedView.keyboardTarget
        var guest = target?.guestSize() ?? .zero
        if guest.width <= 0 || guest.height <= 0 {
            var gw: Int32 = 0, gh: Int32 = 0
            winios_screen_size(&gw, &gh)
            guest = CGSize(width: CGFloat(gw), height: CGFloat(gh))
        }
        let r = GameSurfaceLayout.rect(guest: guest, aspect: target?.drawableAspect() ?? .zero,
                                       bounds: view.bounds, mode: tvMode)
        if host.frame != r { host.frame = r }
        if ObeliskLinuxSession.shared.isGameSession, let desktop = ObeliskLinuxSession.shared.desktopLayer() {
            if desktop.superlayer !== host.layer { host.layer.addSublayer(desktop) }
            CATransaction.begin(); CATransaction.setDisableActions(true)
            desktop.frame = host.bounds
            desktop.contentsScale = window?.screen.scale ?? desktop.contentsScale
            CATransaction.commit()
        }
        // Steam/Dock and desktop sessions draw through the winios compositor, not this host view.
        winios_compositor_set_host(Unmanaged.passUnretained(view).toOpaque(), 1)
    }

    /// The game's view back on the phone's window (the TV mirrors the phone again).
    @MainActor private static func moveToPhone(reason: String) {
        active = false
        removeBackdrop()
        let host = MetalHostView.shared
        host.removeFromSuperview()
        if let phone = MetalBackedView.keyboardTarget?.window {
            phone.addSubview(host)
            winios_compositor_set_host(Unmanaged.passUnretained(phone).toOpaque(), 0)   // desktop/Dock sessions
        }
        MetalBackedView.refreshDisplayMode(reason: "external-gone")
        LogStore.shared.log("[tv-full-screen] game view back on the phone (\(reason))")
    }

    /// The phone's game area says where the picture went (ManicEmu leaves its controller skin
    /// there). It sits in MetalBackedView, below the controls and every presented screen, and
    /// takes no touches, so touches still reach the game as its pointer (Pointer settings).
    @MainActor static func placeBackdrop() {
        guard active, let target = MetalBackedView.keyboardTarget else { return }
        let b = backdrop ?? TVBackdropView(frame: target.bounds)
        backdrop = b
        if b.superview !== target {
            b.removeFromSuperview()
            b.frame = target.bounds
            target.insertSubview(b, at: 0)
        }
    }

    @MainActor private static func removeBackdrop() {
        backdrop?.removeFromSuperview()
        backdrop = nil
    }

    /// Log only (tv-lag): what iOS says about the second screen and where sound
    /// goes, so a report of slow controls on a TV shows whether the picture
    /// travels by cable or by AirPlay, the TV's own delay as iOS knows it, and
    /// the refresh rate the game view is drawn at. Changes nothing.
    /// env.MADEIRA_TV_LAG_LOG=0 in madeira.cfg turns the lines off.
    @MainActor static func logLatencyFacts(_ scene: UIWindowScene, why: String) {
        guard MadeiraConfig.flag("MADEIRA_TV_LAG_LOG") else { return }
        let screen = scene.screen
        let mode = screen.currentMode?.size ?? .zero
        let best = screen.preferredMode?.size ?? .zero
        let session = AVAudioSession.sharedInstance()
        let ports: String = session.currentRoute.outputs.map { $0.portType.rawValue }.joined(separator: ",")
        let host = MetalHostView.shared
        let drawable: CGSize = host.metalLayer.drawableSize
        let onSecond: String = host.window?.windowScene === scene ? "yes" : "not yet"
        let scale: Double = Double(screen.scale)
        let fps: Int = screen.maximumFramesPerSecond
        let screenMs: Double = screen.calibratedLatency * 1000
        let soundMs: Double = session.outputLatency * 1000
        let format = "[tv-lag] %@: screen mode %dx%d (best %dx%d) scale %.1f, up to %d fps, screen delay iOS reports %.0f ms (0 = unknown or none), sound out [%@] delay %.0f ms, game layer %dx%d on the second screen %@"
        LogStore.shared.log(String(format: format, why, Int(mode.width), Int(mode.height), Int(best.width), Int(best.height),
                                   scale, fps, screenMs, ports, soundMs, Int(drawable.width), Int(drawable.height), onSecond))
    }

    @MainActor static func disconnect() {
        guard window != nil else { return }
        if active { moveToPhone(reason: "TV gone") }
        window?.isHidden = true
        window = nil
        tvScene = nil
        originalOverscan = nil
        setTVScreen(nil)
        let state = ExternalDisplayState.shared
        state.connected = false
        state.gameOnTV = false
        state.tvSize = .zero
        LogStore.shared.log("[display] external screen gone: game view back on the phone")
    }
}

/// (tv-full-screen) What Settings and the in-game menu show and change about the TV.
/// The choices themselves live in UserDefaults (ExternalDisplay.Prefs).
final class ExternalDisplayState: ObservableObject {
    static let shared = ExternalDisplayState()

    /// A TV or AirPlay screen is connected (its external-display scene exists).
    @Published fileprivate(set) var connected = false
    /// The game's picture is on the TV right now.
    @Published fileprivate(set) var gameOnTV = false
    /// The TV's mode in pixels while one is connected.
    @Published fileprivate(set) var tvSize: CGSize = .zero
    /// This session only (the in-game menu): the game is back on the phone and the TV mirrors it.
    @Published var sessionOnPhone = false {
        didSet { if sessionOnPhone != oldValue { ExternalDisplay.settingsChanged() } }
    }
    @Published var fullScreen: Bool {
        didSet { save(fullScreen, ExternalDisplay.Prefs.fullScreenKey) }
    }
    @Published var resolution: String {
        didSet { save(resolution, ExternalDisplay.Prefs.resolutionKey) }
    }
    @Published var scaling: String {
        didSet { save(scaling, ExternalDisplay.Prefs.scalingKey) }
    }
    @Published var edgeToEdge: Bool {
        didSet { save(edgeToEdge, ExternalDisplay.Prefs.edgeToEdgeKey) }
    }

    private init() {
        fullScreen = ExternalDisplay.Prefs.fullScreen
        resolution = ExternalDisplay.Prefs.resolution
        scaling = ExternalDisplay.Prefs.scaling
        edgeToEdge = ExternalDisplay.Prefs.edgeToEdge
    }

    private func save(_ value: Any, _ key: String) {
        UserDefaults.standard.set(value, forKey: key)
        LogStore.shared.log("[tv-full-screen] setting \(key) = \(value)")
        ExternalDisplay.settingsChanged()
    }
}

/// (tv-full-screen) The phone's game area while the picture plays on the TV.
final class TVBackdropView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false   // touches reach MetalBackedView: the game's pointer
        backgroundColor = .black
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        let icon = UIImageView(image: UIImage(systemName: "tv"))
        icon.tintColor = UIColor.white.withAlphaComponent(0.55)
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 44, weight: .regular)
        let title = UILabel()
        title.text = L("Playing on the TV")
        title.font = .preferredFont(forTextStyle: .headline)
        title.textColor = UIColor.white.withAlphaComponent(0.7)
        let note = UILabel()
        note.text = L("Touches here move the game's pointer. The menu button and touch controls stay on this screen.")
        note.font = .preferredFont(forTextStyle: .footnote)
        note.textColor = UIColor.white.withAlphaComponent(0.45)
        note.numberOfLines = 0
        note.textAlignment = .center
        let stack = UIStackView(arrangedSubviews: [icon, title, note])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, multiplier: 0.8),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
}

/// The TV's black screen holding the game's view (ExternalDisplay.layoutTV).
final class ExternalDisplayController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        view.clipsToBounds = true   // Fill overflows the TV, as it does the phone
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if let scene = view.window?.windowScene { ExternalDisplay.publishScreen(scene) }
        ExternalDisplay.layoutTV()
    }
}

@objc(ExternalDisplaySceneDelegate)   // the name Info.plist's UIApplicationSceneManifest uses
final class ExternalDisplaySceneDelegate: UIResponder, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let ws = scene as? UIWindowScene else { return }
        Task { @MainActor in ExternalDisplay.connect(ws) }
    }
    func sceneDidDisconnect(_ scene: UIScene) {
        Task { @MainActor in ExternalDisplay.disconnect() }
    }
}

final class MadeiraAppDelegate: NSObject, UIApplicationDelegate {
    // (landscape-on-start) Which orientations the app allows right now: all, or landscape only while a game runs.
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        GameOrientation.mask
    }

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let external = connectingSceneSession.role == .windowExternalDisplayNonInteractive
        LogStore.shared.log("[display] scene asked for: role \(connectingSceneSession.role.rawValue), fix \(ExternalDisplay.enabled ? "on" : "off")")
        let config = UISceneConfiguration(name: external ? "External Display" : nil, sessionRole: connectingSceneSession.role)
        if external, ExternalDisplay.enabled {
            config.delegateClass = ExternalDisplaySceneDelegate.self
        }
        return config
    }

    func applicationDidBecomeActive(_ application: UIApplication) {
        ExternalDisplay.adoptExisting()
    }
}

extension UIApplication {
    /// The phone's own scenes: an external-display scene is not a place for
    /// the controls, banners or overlays that look for "the" scene.
    var phoneScenes: [UIScene] {
        connectedScenes.filter { $0.session.role != .windowExternalDisplayNonInteractive }
    }
}

// MARK: Landscape on game start

/// (landscape-on-start) A game can switch the phone to landscape when it starts, and the
/// phone goes back to turning freely when the game ends. The app asks iOS for the rotation
/// (the supported-orientations mask plus a geometry update), which iOS honours even with the
/// Portrait Orientation Lock on; iOS never rotates an app that does not ask.
/// Settings: app-wide `madeira.landscapeOnStart` (Settings › Appearance › In games), and a
/// per-game choice in Game details › Display (`LibraryEntry.landscape`: "on", "off", nil =
/// follow the app-wide setting). `env.MADEIRA_LANDSCAPE_ON_START = 0` turns the feature off.
enum GameOrientation {
    static let key = "madeira.landscapeOnStart"
    static var enabled: Bool { MadeiraConfig.flag("MADEIRA_LANDSCAPE_ON_START") }
    static var appWide: Bool { UserDefaults.standard.bool(forKey: key) }
    /// Read by MadeiraAppDelegate on every rotation decision.
    nonisolated(unsafe) static var mask: UIInterfaceOrientationMask = .allButUpsideDown

    /// A game's choice: "on", "off", or nil for the app-wide setting.
    static func wanted(perGame: String?) -> Bool {
        guard enabled else { return false }
        switch perGame {
        case "on": return true
        case "off": return false
        default: return appWide
        }
    }

    @MainActor static func gameStarted(perGame: String?) {
        guard wanted(perGame: perGame) else { return }
        mask = .landscape
        apply(.landscape)
        fputs("[orientation] landscape for this game (\(perGame ?? "app setting"))\n", stderr)
    }

    @MainActor static func gameEnded() {
        guard mask != .allButUpsideDown else { return }
        mask = .allButUpsideDown
        apply(.allButUpsideDown)
        TouchControlsHost.refreshOrientationLock()   // let go of the landscape lock
    }

    @MainActor private static func apply(_ target: UIInterfaceOrientationMask) {
        for scene in UIApplication.shared.phoneScenes {
            guard let ws = scene as? UIWindowScene else { continue }
            ws.windows.first(where: \.isKeyWindow)?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            // Landscape: rotate now. Back to free: no rotation asked, the phone turns as held.
            guard target == .landscape else { continue }
            ws.requestGeometryUpdate(.iOS(interfaceOrientations: .landscape)) { error in
                fputs("[orientation] rotation not done: \(error.localizedDescription)\n", stderr)
            }
        }
        // The rotation lands a moment later and may post no device-orientation notification:
        // re-frame the controls window once it has settled (and again, in case it was slow).
        if target == .landscape, TouchControlsHost.followsScene {
            for delay in [0.35, 1.0] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    guard mask == .landscape else { return }   // the game already ended
                    TouchControlsHost.attach()
                    TouchControlsHost.refreshOrientationLock()
                    fputs("[orientation] controls window re-framed after rotation (\(delay) s)\n", stderr)
                }
            }
        }
    }
}
