import Cocoa
import Darwin
import ShortcutRecorder
import Sparkle

class App: NSApplication {
    // App Nap stays enabled until the lazy activity token is first accessed.
    private static let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
        reason: "Prevent App Nap to preserve responsiveness")
    static let bundleIdentifier = Bundle.main.bundleIdentifier!
    static let bundleURL = Bundle.main.bundleURL
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as! String
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as! String
    static let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as! String
    static let copyright = Bundle.main.object(forInfoDictionaryKey: "NSHumanReadableCopyright") as! String
    static let repository = "https://github.com/BurntToasters/KeyTab"
    static let issues = "\(repository)/issues"
    static let licence = "\(repository)/blob/v\(version)/LICENCE.md"
    static let appIconReps = CGImage.allNamed("AppIcon.icns")
    static let appIcon: CGImage = appIconReps.max { $0.width < $1.width }!

    override class var shared: App { super.shared as! App }
    static let quitTitle = LocalizedInstruction(NSLocalizedString("Quit %@", comment: "%@ is KeyTab"), [name]).message { $0 }
    static var repositoryAction: Selector { #selector(App.openRepository) }
    static var isTerminating: Bool { ActiveWindowCaptures.isTerminating }
    private static var isVeryFirstSummon = true
    // The first inventory was measured at about 280 ms from request to delivery.
    private static let launchInventoryGraceInMs = 400
    private static var pendingShowSettingsWindow = false
    static var sparkleDelegate: SparkleDelegate?
    static var updaterController: SPUStandardUpdaterController?

    override init() {
        super.init()
        _ = Self.activity
        delegate = self
    }

    required init?(coder: NSCoder) { nil }

    // An alt-tab://activate callback can arrive before permissions and the switcher exist.
    static func resetPreferencesDependentComponents() {
        guard StartupRecovery.started else { return }
        ScreenRecordingPermission.refreshCaptureDemand()
        guard TilesPanel.windowId != nil else { return }
        TilesView.reset()
    }

    static func restart() {
        // Open this exact bundle with -n to avoid invoking applicationShouldHandleReopen on a running copy.
        printStackTrace()
        var arguments = ["-n", Bundle.main.bundlePath]
        #if DEBUG
        CliEvents.stop()
        if QaLifecycle.enabled { arguments += ["--args"] + QaLifecycle.restartArguments }
        #endif
        Process.launchedProcess(launchPath: "/usr/bin/open", arguments: arguments)
        App.shared.terminate(nil)
    }

    static func hideUi(_ keepPreview: Bool = false) {
        guard beginHideUi(keepPreview) else { return }
        endHideUi()
    }

    private static func beginHideUi(_ keepPreview: Bool, focusing window: Window? = nil) -> Bool {
        MainThreadStall.step()
        Logger.debug { "active:\(SwitcherSession.isActive)" }
        guard let session = SwitcherSession.current else { return false }
        DismissalInput.begin()
        session.close()
        // A previous session’s cooldown can mask a cleared badge for up to a second (DB-02).
        Applications.dockBadgeThrottler.reset()
        if let window {
            window.focus(TilesPanel.shared.orderOutOnceFronted(), pressedAt: session.openingPress)
        } else {
            hideTilesPanelWithoutChangingKeyWindow()
        }
        if !keepPreview {
            PreviewPanel.hide()
        }
        return true
    }

    private static func endHideUi() {
        MainThreadStall.step()
        UsageStats.resetSession()
        ContextMenuEvents.toggle(false)
        TrackpadEvents.reset()
        OnboardingPopover.switcherWasDismissed()
        TilesPanel.shared.whenOrderedOut(finishHideUi)
    }

    private static func finishHideUi() {
        MainThreadStall.step()
        // Two event-server round trips (`tapIsEnabled`, then `tapEnable`), measured at up to 8ms on
        // macOS 26.6.2. Behind the focus request rather than in front of it: the tap's callback passes Esc
        // through once `SwitcherSession.isActive` is false. The local monitor discards keys still sent here.
        KeyboardEvents.updateEscapeAbsorptionTap()
        TilesView.endSearchSession()
        CursorEvents.toggle(false)
        Tooltips.hideAll()
        MainMenu.use(.application)
    }

    // A secondary window taking key focus during orderOut would steal focus from the destination app.
    static func hideTilesPanelWithoutChangingKeyWindow() {
        SecondaryWindows.canBecomeKey = false
        TilesPanel.shared.orderOut(nil)
        SecondaryWindows.canBecomeKey = true
    }

    static func focusTarget() {
        guard SwitcherSession.isActive else { return } // already hidden
        if Preferences.mouseHoverEnabled { CursorEvents.applyPendingHover() }
        let selectedWindow = Windows.selectedWindow()
        #if DEBUG
        CliServer.recordSelectionCommit(selectedWindow?.cgWindowId)
        #endif
        Logger.info { selectedWindow?.debugId }
        focusSelectedWindow(selectedWindow)
    }

    @objc static func checkForUpdatesNow(_ sender: NSMenuItem) {
        GeneralTab.checkForUpdatesNow(sender)
    }

    // periphery:ignore:parameters sender - NSMenuItem target/action signature
    @objc static func checkPermissions(_ sender: NSMenuItem) {
        showPermissionsWindow()
    }

    @objc static func openRepository() {
        NSWorkspace.shared.open(URL(string: repository)!)
    }

    @objc static func showDebugLogsWindow() {
        showSecondaryWindow(DebugLogsWindow.shared ?? DebugLogsWindow())
    }

    @objc static func showSettingsWindow() {
        guard Menubar.isInitialized else {
            pendingShowSettingsWindow = true
            return
        }
        let settings = SettingsWindow.shared ?? SettingsWindow()
        showSecondaryWindow(settings)
        if !settings.isVisible, SettingsWindow.shared === settings {
            let window = SettingsWindow()
            showSecondaryWindow(window)
            window.orderFrontRegardless()
        }
    }

    @objc static func showAboutWindow() {
        showSecondaryWindow(AboutWindow.shared ?? AboutWindow())
    }

    static func showSecondaryWindow(_ window: NSWindow) {
        DismissalInput.cancel()
        NSScreen.updatePreferred()
        App.shared.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        // Applying a corrupt saved frame can raise NSInternalInconsistencyException (f481d5b0).
        var restored = false
        ObjCExceptionCatcher.catching { restored = window.setFrameUsingName(window.frameAutosaveName) }
        if !restored {
            NSScreen.preferred?.repositionPanel(window)
            window.center()
        }
    }

    #if DEBUG
    static func replayFirstLaunchForQa() {
        endFirstLaunchWithPopoverOrSettings()
    }
    #endif

    private static func endFirstLaunchWithPopoverOrSettings() {
        guard !Preferences.settingsWindowShownOnFirstLaunch, OnboardingPopover.show() else {
            showSettingsWindowOnFirstLaunchIfNeeded()
            return
        }
    }

    @discardableResult
    private static func showSettingsWindowOnFirstLaunchIfNeeded() -> Bool {
        guard !Preferences.settingsWindowShownOnFirstLaunch else { return false }
        showAndCenterSettingsWindowOnFirstLaunch()
        return true
    }

    private static func showAndCenterSettingsWindowOnFirstLaunch() {
        showAndCenterSettingsWindow()
        Preferences.markSettingsWindowShownOnFirstLaunch()
    }

    // Before the first autosave, centering during construction can leave Settings in the lower-left corner.
    static func showAndCenterSettingsWindow() {
        showSettingsWindow()
        if let window = SettingsWindow.shared {
            NSScreen.preferred?.repositionPanel(window)
            window.center()
        }
    }

    static func showPermissionsWindow() {
        PermissionsWindow.show()
    }

    static func showUi(_ shortcutIndex: Int) {
        guard let slot = ShortcutSlot(rawValue: shortcutIndex) else { return }
        showUiOrCycleSelection(slot.profile, true)
    }

    @objc static func showUiFromShortcut0() {
        showUi(0)
    }

    static func cycleSelection(_ direction: Direction, allowWrap: Bool = true) {
        SwitcherSession.current?.searchDiscovery.lastNavigationAt = ProcessInfo.processInfo.systemUptime
        if direction == .up || direction == .down {
            Windows.navigateVertically(down: direction == .down, allowWrap: allowWrap)
        } else {
            Windows.cycleSelectedWindowIndex(direction.step(), allowWrap: allowWrap)
        }
        TilesView.scrollView.tiles.cancelDraggingTimer()
        CursorEvents.resetDeadzone()
    }

    static func previousWindowShortcutWithRepeatingKey() {
        cycleSelection(.trailing)
        KeyRepeatTimer.startRepeatingKeyPreviousWindow()
    }

    static func focusSelectedWindow(_ selectedWindow: Window?) {
        MainThreadStall.step()
        let window = MissionControl.state().isWindowOverview ? nil : selectedWindow
        guard beginHideUi(window != nil, focusing: window) else { return } // already hidden
        if let window, Preferences.cursorFollowFocus == .always || (
            Preferences.cursorFollowFocus == .differentScreen && (Spaces.screenSpacesMap.first { $0.value.contains { space in window.spaceIds.contains(space) } })?.key != NSScreen.active()?.cachedUuid()) {
            moveCursorToSelectedWindow(window)
        }
        endHideUi()
    }

    static func moveCursorToSelectedWindow(_ window: Window) {
        let referenceWindow = window.referenceWindowForTabbedWindow()
        guard let position = referenceWindow?.position, let size = referenceWindow?.size else { return }
        let point = CGPoint(x: position.x + size.width / 2, y: position.y + size.height / 2)
        CGWarpMouseCursorPosition(point)
    }

    static func refreshOpenUiAfterExternalEvent(_ windowsToScreenshot: [Window], immediately: Bool = false) {
        WindowThumbnails.refreshAsync(windowsToScreenshot)
        guard let session = SwitcherSession.current else { return }
        session.catalogueNeedsRefresh = !immediately
        if immediately {
            // Attention changes the default destination. A release can be next in the input queue.
            guard Windows.updatesBeforeShowing() else { return hideUi() }
            Windows.updateSelectedWindow()
        }
        requestPresentation(.layout, for: session, urgent: immediately)
    }

    static func requestPresentation(_ work: RepaintCoalescer.Work, for session: SwitcherSession, urgent: Bool = false) {
        guard session.gridIsPresented, SwitcherSession.current === session else { return }
        session.repaints.request(work, urgent: urgent) { [weak session] work in
            guard let session, SwitcherSession.current === session, session.gridIsPresented else { return }
            switch work {
            case .selection: presentSelection(session)
            case .layout:
                let reconcile = session.catalogueNeedsRefresh
                session.catalogueNeedsRefresh = false
                if reconcile, !Windows.updatesBeforeShowing() { return hideUi() }
                refreshUi(true, reconcileSelection: reconcile)
            }
        }
    }

    #if DEBUG
    static func deferRepaintsForQa(_ milliseconds: Int) {
        SwitcherSession.current?.repaints.deferRepaints(milliseconds: milliseconds)
    }
    #endif

    static func refreshUiAfterSearchChange() {
        guard let session = SwitcherSession.current else { return }
        Windows.updateSelectedWindow()
        if session.gridIsPresented { refreshUi(true, reconcileSelection: false) }
    }

    @discardableResult
    private static func refreshUi(_ preserveScrollPosition: Bool = false, reconcileSelection: Bool = true,
                                  opening: SwitcherSession.Opening? = nil) -> Bool {
        MainThreadStall.step()
        guard let session = SwitcherSession.current else { return false }
        if reconcileSelection { Windows.updateSelectedWindow() }
        let preservedScrollOrigin = preserveScrollPosition ? TilesView.currentScrollOrigin() : nil
        let dump = Windows.tileDump()
        guard SwitcherSession.current === session else { return false }
        TilesPanel.shared.updateContents(preservedScrollOrigin)
        guard SwitcherSession.current === session else { return false }
        if let opening {
            guard opening.session === session else { return false }
            let stale = session.catalogueNeedsRefresh || WindowServerEvents.hasPendingDeparture
            if opening.deferStaleLayout(stale, retry: { buildUiAndShowPanel($0, listChangedSincePress: true) }) {
                if let dump { Logger.debug { "show[discardedLayout] \(dump)" } }
                return false
            }
        }
        if let dump { Logger.debug { "show[refreshUi] \(dump)" } }
        presentSelection(session, afterLayout: true)
        Applications.refreshBadgesAsync()
        return true
    }

    private static func presentSelection(_ session: SwitcherSession, afterLayout: Bool = false) {
        let intent = session.takePresentation()
        TilesView.presentSelection(session, scrollTo: intent.scrollTarget ?? (session.gridIsPresented ? nil : session.selectedTarget))
        guard session.gridIsPresented, SwitcherSession.current === session else { return }
        TilesView.requestTileResponder(intent.responderTarget ?? (afterLayout ? session.selectedTarget : nil), session)
        if afterLayout || intent.refreshPreview { WindowThumbnails.previewSelectedIfNeeded() }
        if intent.refreshPreview { WindowThumbnails.fetchPreviewFrames() }
    }

    static func showUiOrCycleSelection(_ profile: SwitcherProfile, _ forceDoNothingOnRelease: Bool, _ pressedAt: DispatchTime? = nil) {
        guard StartupRecovery.hasAllInputs else { return }
        MainThreadStall.step()
        if !SwitcherSession.isActive { DismissalInput.cancel() }
        OnboardingPopover.switcherWasSummoned()
        let shortcutIndex = profile.index
        let (session, firstSummon) = SwitcherSession.open(profile: profile, pressedAt: pressedAt)
        if firstSummon { KeyboardEvents.enableEscapeAbsorptionForSession() }
        session.forceDoNothingOnRelease = forceDoNothingOnRelease
        Logger.debug { "isFirstSummon:\(firstSummon) shortcutIndex:\(shortcutIndex)" }
        UsageStats.recordTrigger(shortcutIndex)
        if firstSummon || session.profile != profile {
            NSScreen.updatePreferred()
            guard NSScreen.preferred != nil else { return hideUi() }
            let isLaunchSummon = isVeryFirstSummon
            if isVeryFirstSummon {
                Windows.endStartupOrderSeeding()
                isVeryFirstSummon = false
            }
            if !firstSummon { SearchDiscoveryHint.shared.cancel() }
            session.changeProfile(to: profile)
            let opening = session.opening
            session.startSearchSession(Preferences.effectiveShortcutStyle(shortcutIndex) == .searchOnRelease)
            if !Windows.updatesBeforeShowing() { hideUi(); return }
            guard opening.session != nil else { return }
            Windows.setInitialSelectedAndHoveredWindowIndex()
            // A second shortcut can change the appearance while the panel is still ordered front.
            TilesPanel.shared.alphaValue = 0
            // TextEdit arrived 13 ms before Finder in C-01. A nonempty launch inventory can still omit the front app.
            let awaitingLaunchInventory = isLaunchSummon && (Windows.list.isEmpty || WindowSurfaceInventory.isDiscoveryPending)
            if awaitingLaunchInventory { Applications.manuallyRefreshAllWindows() }
            let displayDelay = awaitingLaunchInventory
                ? DispatchTimeInterval.milliseconds(max(Preferences.windowDisplayDelayInMs, launchInventoryGraceInMs))
                : Preferences.windowDisplayDelay
            if displayDelay == DispatchTimeInterval.milliseconds(0) {
                showAfterActivation(opening, delayed: false)
            } else {
                // Keep the full startup discovery grace. Queue even an elapsed deadline so dismissal can cancel it.
                let now = DispatchTime.now()
                let start = awaitingLaunchInventory ? now : min(pressedAt ?? now, now)
                let deadline = start + displayDelay
                opening.wait(.delay, until: deadline) { showAfterActivation($0, delayed: true) }
                if deadline > now, !awaitingLaunchInventory { TilesView.prepareGridDuringDelay(session) }
            }
        } else {
            cycleSelection(.leading)
            KeyRepeatTimer.startRepeatingKeyNextWindow()
        }
    }

    private static func showAfterActivation(_ opening: SwitcherSession.Opening, delayed: Bool) {
        guard let session = opening.session else { return }
        guard let deadline = WindowServerEvents.displayDeadline(Preferences.appsToShow(session.shortcutIndex)) else {
            // A merge can queue the departures of the old windows during the shortcut handler.
            // Give that batch one main queue turn before filtering, without waiting for a tab read.
            if WindowServerEvents.hasPendingDeparture {
                opening.wait(.delay, until: .now()) { buildUiAndShowPanel($0, listChangedSincePress: true) }
                return
            }
            return buildUiAndShowPanel(opening, listChangedSincePress: delayed)
        }
        opening.wait(.activation, until: deadline) { buildUiAndShowPanel($0, listChangedSincePress: true) }
    }

    static func frontmostAppConfirmed() {
        guard let opening = SwitcherSession.current?.opening, opening.awaitsActivation else { return }
        DispatchQueue.main.async { [weak opening] in opening?.resume(.activation) }
    }

    private static func buildUiAndShowPanel(_ opening: SwitcherSession.Opening, listChangedSincePress: Bool) {
        MainThreadStall.step()
        guard let session = opening.session, opening.beginPresentation() else { return }
        // Finder published three inactive tabs 28 ms before launch grace expired. Refilter before the first frame.
        if listChangedSincePress || session.catalogueNeedsRefresh {
            session.catalogueNeedsRefresh = false
            guard Windows.updatesBeforeShowing() else { return hideUi() }
        }
        guard opening.session != nil else { return }
        TilesView.prepareSearchFieldForPresentation(session)
        Appearance.update()
        guard opening.session != nil else { return }
        TilesView.swapBackgroundViewIfNeeded()
        guard opening.session != nil else { return }
        guard refreshUi(opening: opening), opening.session != nil else { return }
        TilesPanel.shared.show()
        guard opening.didPresent() else { return }
        TilesView.requestTileResponder(session.selectedTarget, session)
        WindowThumbnails.previewSelectedIfNeeded()
        if TilesView.isSearchEditing {
            TilesView.enableSearchEditing()
        }
        guard opening.isPresented else { return }
        KeyRepeatTimer.startRepeatingKeyNextWindow()
        refreshCapturesAfterPresenting(opening)
    }

    private static func refreshCapturesAfterPresenting(_ opening: SwitcherSession.Opening) {
        // Capture requests also send work to WindowServer. Let the panel commit its first frame.
        DispatchQueue.main.async { [weak opening] in
            guard let opening, opening.isPresented else { return }
            #if DEBUG
            Logger.debug { "show[firstFrameReady]" }
            #endif
            Applications.refreshWindowServerTitles(opening)
            WindowThumbnails.fetchPreviewFrames()
            WindowThumbnails.refreshViewport()
        }
    }

    static func checkIfShortcutsShouldBeDisabled(for app: Application) {
        let disabled = ExceptionMatcher.disablesShortcuts(app.state, isFullscreen: attendedWindowIsFullscreen(app),
                                                          exceptions: Preferences.exceptions)
        KeyboardEvents.toggleGlobalShortcuts(disabled)
        if disabled && SwitcherSession.isActive { hideUi() }
    }

    private static func attendedWindowIsFullscreen(_ app: Application) -> Bool {
        let windows = Windows.list.lazy.compactMap { window -> FullscreenWindowEvidence? in
            guard window.application === app, let wid = window.cgWindowId else { return nil }
            return FullscreenWindowEvidence(identity: WindowIdentity(process: app.process, wid: wid),
                isFullscreen: window.isFullscreen, isOnCurrentSpace: window.spaceIds.contains(Spaces.currentSpaceId))
        }
        return ShortcutExceptionContextResolver.isFullscreen(AttentionEngine.currentUserContext, process: app.process,
            activeWindowIsFullscreen: app.focusedWindow?.isFullscreen == true, windows: windows)
    }

    static func continueAppLaunchAfterPermissionsAreGranted() {
        guard StartupRecovery.beginInstallation() else { return }
        PermissionsWindow.shared?.close()
        Logger.info { "System permissions are granted; continuing launch" }
        NSScreen.updatePreferred()
        Appearance.update()
        TilesPanel.updateCaptureLimits()
        // Discovery starts as soon as Accessibility is granted, so windows found while the permissions window
        // still waited on Screen Recording fetched their app icon at size zero, and got none
        Set(Windows.list.map { $0.application }).forEach { $0.fetchAppIcon() }
        Menubar.initialize()
        MainMenu.create()
        _ = TilesPanel.shared
        PreviewPanel.prepare()
        Spaces.refresh()
        Screens.refresh()
        ScreensEvents.observe()
        SystemAppearanceEvents.observe()
        SystemScrollerStyleEvents.observe()
        InputSourceEvents.observe()
        ScreenLockEvents.observe()
        SleepWakeEvents.observe()
        NativeAppWindows.source.start()
        Applications.initialDiscovery()
        KeyboardEvents.addEventHandlers()
        guard !StartupRecovery.isRecovering else { return }
        // The already active app receives no didActivateApplication at launch (AltTab #5842).
        if let frontmostPid = Applications.frontmostPid, let frontmostApp = Applications.findOrCreate(frontmostPid) {
            checkIfShortcutsShouldBeDisabled(for: frontmostApp)
        }
        CursorEvents.observe()
        guard !StartupRecovery.isRecovering else { return }
        TrackpadEvents.observe()
        guard StartupRecovery.hasAllInputs else { return StartupRecovery.failed("input setup incomplete") }
        // With the other taps, not with `WindowServerEvents`: it needs Accessibility (`tapCreate` returns nil
        // without it) and the input-devices runloop, neither of which exists before this point.
        WindowAttentionEvents.observe()
        AxObserverRegistry.startRecoveryTicks()
        #if DEBUG
        CliEvents.observe()
        #endif
        let sparkleDelegate = SparkleDelegate()
        App.sparkleDelegate = sparkleDelegate
        App.updaterController = SPUStandardUpdaterController(
            startingUpdater: false,
            updaterDelegate: sparkleDelegate,
            userDriverDelegate: nil)
        #if DEBUG
        if !Preferences.qaPristine && !QaLifecycle.enabled {
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) { App.updaterController?.startUpdater() }
        }
        #else
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { App.updaterController?.startUpdater() }
        #endif
        PreferencesEvents.initialize()
        #if DEBUG
        BenchmarkRunner.startIfNeeded()
        #endif
        endFirstLaunchWithPopoverOrSettings()
        if pendingShowSettingsWindow {
            pendingShowSettingsWindow = false
            showSettingsWindow()
        }
        #if DEBUG
        if !QAMenu.suppressed {
            QAMenu.shared = QAMenu()
            QAMenu.shared?.orderFront(nil)
            if QAMenu.openSettingsOnLaunch { App.showSettingsWindow() }
            if QAMenu.graphEnabled { DebugMenu.setEnabled(true) }
        }
        #endif
        SearchDiscoveryHint.shared.initialize()
        UsageStats.prune()
        // Created now rather than on the first prompt: its observers cancel prompts queued before that.
        StartupRecovery.becameReady()
        #if DEBUG
        if QaLifecycle.enabled, StartupRecovery.ready { QaLifecycle.launchCount += 1 }
        #endif
        DispatchQueue.main.async { Applications.manuallyRefreshAllWindows() }
        Logger.info { "Finished launching KeyTab" }
    }
}

extension App: NSApplicationDelegate {
    func applicationDidFinishLaunching(_ aNotification: Notification) {
        App.shared.disableRelaunchOnLogin()
        Logger.initialize()
        MainThreadStall.observe()
        #if DEBUG
        MainThreadWatchdog.start()
        #endif
        Logger.info { "Launching KeyTab \(App.version)" }
        #if DEBUG
        if QaLifecycle.enabled {
            CliEvents.observe()
        }
        #endif
        Preferences.initialize()
        // The move dialog runs a nested main loop and can relaunch. Window discovery needs a complete model.
        #if DEBUG
        UserDefaults.standard.set(true, forKey: "NSConstraintBasedLayoutVisualizeMutuallyExclusiveConstraints")
        #else
        MoveToApplicationsFolder.promptIfNeeded()
        #endif
        StapledTicket.parkInBackground()
        // The WindowServer tap can collect surfaces before Accessibility is granted.
        WindowServerEvents.observe()
        AXUIElement.setGlobalTimeout()
        PreferencesPersistenceCheck.runInBackground()
        SystemPermissions.ensurePermissionsAreGranted()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        App.showSettingsWindow()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Symbolic hotkeys remain disabled after the app quits.
        setNativeCommandTabEnabled(true)
        UsageStats.flushNow()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Logger.info { "" }
        makeSureAllCapturesAreFinished()
        StapledTicket.restoreBeforeExit()
        return .terminateNow
    }
}
