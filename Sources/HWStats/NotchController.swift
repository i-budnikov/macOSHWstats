import AppKit
import HWCore
import Observation
import SwiftUI

@MainActor @Observable
final class PanelModel {
    var isExpanded = false
    var notchSize = CGSize.zero
    var hasNotch = false
}

private final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    // AppKit would otherwise push the window below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class NotchController: NSObject {
    private let model = PanelModel()
    private let panel = NotchPanel(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
    )
    private var geometry = NotchGeometry(screenFrame: .zero, leftWidth: nil, rightWidth: nil, topInset: 0)
    private var hover = HoverState()
    private var openTimer: Timer?
    private var closeTimer: Timer?
    private var isTrackingMenu = false
    private var monitors: [Any] = []

    init(store: StatsStore) {
        super.init()
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.ignoresMouseEvents = true

        let view = FirstMouseHostingView(rootView: PanelView(model: model, store: store))
        view.safeAreaRegions = []
        view.sizingOptions = []
        panel.contentView = view

        layout()
        panel.orderFrontRegardless()

        let global = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            MainActor.assumeIsolated { self?.evaluate() }
        }
        let local = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
            MainActor.assumeIsolated { self?.evaluate() }
            return event
        }
        monitors = [global, local].compactMap { $0 }

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        center.addObserver(self, selector: #selector(menuBegan), name: NSMenu.didBeginTrackingNotification, object: nil)
        center.addObserver(self, selector: #selector(menuEnded), name: NSMenu.didEndTrackingNotification, object: nil)

        // The pointer may already be resting on the notch.
        evaluate()
    }

    func close() {
        hover = HoverState()
        apply()
    }

    @objc private func screensChanged() {
        close()
        layout()
    }

    @objc private func menuBegan() { isTrackingMenu = true }
    @objc private func menuEnded() { isTrackingMenu = false }

    private func layout() {
        let screens = NSScreen.screens
        guard let screen = screens.first(where: { $0.safeAreaInsets.top > 0 && $0.auxiliaryTopLeftArea != nil })
            ?? screens.first
        else { return }
        geometry = NotchGeometry(
            screenFrame: screen.frame,
            leftWidth: screen.auxiliaryTopLeftArea?.width,
            rightWidth: screen.auxiliaryTopRightArea?.width,
            topInset: screen.safeAreaInsets.top
        )
        model.hasNotch = geometry.hasNotch
        model.notchSize = geometry.hotZone.size
        panel.setFrame(geometry.panelFrame(size: PanelView.size), display: true)
    }

    private func evaluate() {
        let pointer = NSEvent.mouseLocation
        let changed = hover.update(
            inHotZone: NotchGeometry.contains(geometry.hotZone, pointer),
            // A held button keeps the panel up while the slider is dragged past its edge.
            inPanel: hover.isOpen
                && (isTrackingMenu || NSEvent.pressedMouseButtons & 1 != 0
                    || NotchGeometry.contains(panel.frame.insetBy(dx: -8, dy: -8), pointer)),
            at: ProcessInfo.processInfo.systemUptime
        )
        if changed { apply() }

        // A resting pointer sends no events, so the dwell needs its own wake-up.
        if !hover.isOpen, hover.isPending, openTimer?.isValid != true {
            openTimer = timer(after: HoverState.openDelay + 0.005, repeats: false)
        }
    }

    private func apply() {
        openTimer?.invalidate()
        closeTimer?.invalidate()
        closeTimer = hover.isOpen ? timer(after: 1.0 / 15, repeats: true) : nil
        panel.ignoresMouseEvents = !hover.isOpen
        if hover.isOpen { panel.orderFrontRegardless() }
        model.isExpanded = hover.isOpen
    }

    private func timer(after interval: TimeInterval, repeats: Bool) -> Timer {
        let timer = Timer(timeInterval: interval, repeats: repeats) { [weak self] _ in
            MainActor.assumeIsolated { self?.evaluate() }
        }
        // Common modes keep it running while a menu is tracked.
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }
}
