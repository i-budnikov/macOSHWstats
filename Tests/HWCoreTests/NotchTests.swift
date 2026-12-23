import CoreGraphics
import Foundation
import Testing
@testable import HWCore

private let geometry = NotchGeometry(
    screenFrame: CGRect(x: 0, y: 0, width: 1728, height: 1117), leftWidth: 771.5, rightWidth: 771.5, topInset: 32
)

@Test func notchRectAndTopEdge() {
    #expect(geometry.hotZone == CGRect(x: 771.5, y: 1085, width: 185, height: 32))
    #expect(NotchGeometry.contains(geometry.hotZone, CGPoint(x: 864, y: 1117)))
    #expect(!NotchGeometry.contains(geometry.hotZone, CGPoint(x: 771, y: 1117)))
    #expect(geometry.panelFrame(size: CGSize(width: 600, height: 270)).maxY == 1117)
}

@Test func screenWithoutNotch() {
    let plain = NotchGeometry(
        screenFrame: CGRect(x: 100, y: 0, width: 1000, height: 800), leftWidth: nil, rightWidth: nil, topInset: 0
    )
    #expect(!plain.hasNotch)
    #expect(plain.hotZone == CGRect(x: 510, y: 798, width: 180, height: 2))
}

@Test func opensAfterDwell() {
    var hover = HoverState()
    let changed1 = hover.update(inHotZone: true, inPanel: false, at: 0)
    #expect(!changed1)
    let changed2 = hover.update(inHotZone: true, inPanel: false, at: 0.05)
    #expect(!changed2)
    let changed3 = hover.update(inHotZone: true, inPanel: false, at: 0.09)
    #expect(changed3)
    #expect(hover.isOpen)
}

@Test func leavingDuringDwellCancels() {
    var hover = HoverState()
    hover.update(inHotZone: true, inPanel: false, at: 0)
    hover.update(inHotZone: false, inPanel: false, at: 0.05)
    #expect(!hover.isPending)
    let changed4 = hover.update(inHotZone: true, inPanel: false, at: 0.1)
    #expect(!changed4)
    #expect(!hover.isOpen)
}

@Test func closesAfterDelayUnlessPointerReturns() {
    var hover = HoverState()
    hover.update(inHotZone: true, inPanel: false, at: 0)
    hover.update(inHotZone: true, inPanel: false, at: 1)
    hover.update(inHotZone: false, inPanel: false, at: 2)
    hover.update(inHotZone: false, inPanel: true, at: 2.2)
    hover.update(inHotZone: false, inPanel: false, at: 2.3)
    let changed5 = hover.update(inHotZone: false, inPanel: false, at: 2.5)
    #expect(!changed5)
    let changed6 = hover.update(inHotZone: false, inPanel: false, at: 2.56)
    #expect(changed6)
    #expect(!hover.isOpen)
}
