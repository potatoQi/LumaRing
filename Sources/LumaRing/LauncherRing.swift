import AppKit
import LumaRingCore

extension RingView {
    var launcherPages: Int { RingGeometry.pageCount(total: launcherApps.count, size: launcherPageSize) }
    private var launcherRange: Range<Int> {
        RingGeometry.pageRange(page: launcherPage, total: launcherApps.count, size: launcherPageSize)
    }
    var visibleLauncherApps: [LauncherRecord] { Array(launcherApps[launcherRange]) }
    func launcherPoint(_ index: Int) -> CGPoint {
        RingGeometry.point(angle: RingGeometry.angle(index: index, count: launcherRange.count), radius: RingGeometry.windowRadius)
    }
    func launcherTarget(at point: CGPoint) -> LauncherRecord? {
        guard showsLauncher, let index = RingGeometry.index(at: point, count: launcherRange.count,
            inner: RingGeometry.windowInner, outer: RingGeometry.windowOuter) else { return nil }
        return launcherApps[launcherRange.lowerBound + index]
    }
    func updateOption(pressed: Bool, allowEntry: Bool = true) {
        guard pressed != optionPressed else { return }
        optionPressed = pressed
        if !pressed { if showsLauncher && !launcherPinned { endLauncherMode() }; return }
        guard allowEntry, !isEditingName, !showsWindowArc, !isPointerDown, !isContextMenuOpen else { return }
        guard !showsLauncher else { return }
        enterLauncherMode(pinned: false)
    }
    private func enterLauncherMode(pinned: Bool) {
        centerClickWork?.cancel(); centerClickWork = nil
        // A keyboard hold is not a pointer interaction: keep the double-tap
        // recognizer independent of keyboard-driven launcher presentation.
        if pinned { onPointerInteraction?() }
        onLauncherModeEntered?()
        clearSelection()
        launcherPinned = pinned
        showsLauncher = true; launcherPage = 0; hoveredLauncher = nil
        refresh()
    }
    @discardableResult func toggleLauncherFromCenter(at point: CGPoint) -> Bool {
        guard !isEditingName, !isContextMenuOpen, !isPointerDown, !showsWindowArc,
              hypot(point.x - RingGeometry.center.x, point.y - RingGeometry.center.y) < RingGeometry.appInner,
              !CGRect(x: 218, y: 208, width: 44, height: 14).contains(point) else { return false }
        centerClickWork?.cancel(); centerClickWork = nil
        if showsLauncher { onPointerInteraction?(); endLauncherMode() }
        else { enterLauncherMode(pinned: true) }
        return true
    }
    func scheduleCenterSettings() {
        // Leave the first click available for a double-click before opening settings.
        centerClickWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.window?.isVisible == true, !self.showsLauncher,
                  !self.isEditingName, !self.isContextMenuOpen, !self.isPointerDown else { return }
            self.centerClickWork = nil
            self.onSettings?()
        }
        centerClickWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval, execute: work)
    }
    func endLauncherMode() {
        cancelPointerInteraction()
        launcherPinned = false
        showsLauncher = false; hoveredLauncher = nil
        clearSelection()
        refresh()
    }
    func changeLauncherPage(_ direction: Int) {
        guard showsLauncher, !isPointerDown else { return }
        launcherPage = RingGeometry.wrapped(launcherPage + direction, count: launcherPages)
        hoveredLauncher = nil
        refresh()
    }
    func activateLauncher(at point: CGPoint) {
        if let record = launcherTarget(at: point) {
            if record.available { onLaunchApp?(record.app) }
        } else if CGRect(x: 218, y: 208, width: 44, height: 14).contains(point), launcherPages > 1 {
            changeLauncherPage(point.x < RingGeometry.center.x ? -1 : 1)
        } else if hypot(point.x - RingGeometry.center.x, point.y - RingGeometry.center.y) > RingGeometry.windowOuter {
            onClose?()
        }
    }
    func changeContentMode(_ mode: AppContentMode, for app: AppRecord) {
        guard BrowserAdapters.supports(app.bundleID), !showsLauncher else { return }
        options.appContentModes[app.bundleID] = mode
        clearSelection()
        select(app)
        onVisibleAppsChanged?()
    }

    func drawLauncher() {
        let dark = NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let center = RingGeometry.center
        let disk = NSBezierPath(ovalIn: NSRect(x: center.x - 118, y: center.y - 118, width: 236, height: 236))
        let visible = visibleLauncherApps
        let compact = visible.count > 16
        let selected = visible.first { $0.app.id == hoveredLauncher }
        let showActions = launcherInnerArtwork != nil && !compact
        if showActions { launcherInnerArtwork?(launcherPages > 1) }
        (dark ? NSColor.darkGray : NSColor.lightGray)
            .withAlphaComponent(showActions ? 0.30 : 0.85).setFill(); disk.fill()
        let paragraph = NSMutableParagraphStyle(); paragraph.alignment = .center; paragraph.lineBreakMode = .byTruncatingTail
        func text(_ value: String, rect: NSRect, size: CGFloat, color: NSColor = .labelColor) {
            (value as NSString).draw(in: rect, withAttributes: [.font: NSFont.systemFont(ofSize: size), .foregroundColor: color, .paragraphStyle: paragraph])
        }
        let title = selected?.app.name ?? L10n.text("常用应用", "Favorites")
        if !showActions { RingCenterLabel.draw(title: title,
            detail: launcherApps.isEmpty ? L10n.text("在设置中添加应用", "Add apps in Settings") : (launcherPinned ? L10n.text("双击中心返回", "Double-click") : L10n.text("松开 ⌥ 返回", "Release ⌥")),
            paging: launcherPages > 1) }
        if launcherPages > 1 { RingCenterLabel.page("‹  \(launcherPage + 1)/\(launcherPages)  ›", in: NSRect(x: 215, y: 207, width: 50, height: 15)) }
        let iconSize: CGFloat = visible.count <= 14 ? 34 : 30
        let labelWidth: CGFloat = visible.count <= 14 ? 64 : 52
        for (index, record) in visible.enumerated() {
            if record.app.id == hoveredLauncher, let context = NSGraphicsContext.current?.cgContext {
                NSGraphicsContext.saveGraphicsState()
                NSColor.controlAccentColor.withAlphaComponent(dark ? 0.25 : 0.12).setFill()
                context.addPath(RingGeometry.sectorPath(index: index, count: visible.count,
                    inner: RingGeometry.windowInner, outer: RingGeometry.windowOuter)); context.fillPath()
                NSGraphicsContext.restoreGraphicsState()
            }
            let p = launcherPoint(index)
            let icon = NSRect(x: p.x - iconSize / 2, y: p.y - iconSize / 2 + (compact ? 0 : 5), width: iconSize, height: iconSize)
            record.icon.draw(in: icon,
                from: .zero, operation: .sourceOver, fraction: record.available ? 1 : 0.25)
            if compact { continue }
            text(record.app.name, rect: NSRect(x: p.x - labelWidth / 2, y: icon.minY - 17, width: labelWidth, height: 13), size: 9,
                 color: record.available ? .labelColor : .tertiaryLabelColor)
        }
    }
}
