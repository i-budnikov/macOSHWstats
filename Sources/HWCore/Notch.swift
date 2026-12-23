import CoreGraphics
import Foundation

/// Where the notch (or its substitute) is, in global screen coordinates with y growing upwards.
public struct NotchGeometry: Sendable, Equatable {
    public let screenFrame: CGRect
    public let hotZone: CGRect
    public let hasNotch: Bool

    public init(screenFrame: CGRect, leftWidth: CGFloat?, rightWidth: CGFloat?, topInset: CGFloat) {
        self.screenFrame = screenFrame
        if let leftWidth, let rightWidth, topInset > 0 {
            hasNotch = true
            hotZone = CGRect(
                x: screenFrame.minX + leftWidth, y: screenFrame.maxY - topInset,
                width: screenFrame.width - leftWidth - rightWidth, height: topInset
            )
        } else {
            hasNotch = false
            hotZone = CGRect(x: screenFrame.midX - 90, y: screenFrame.maxY - 2, width: 180, height: 2)
        }
    }

    public func panelFrame(size: CGSize) -> CGRect {
        CGRect(
            x: (hotZone.midX - size.width / 2).rounded(), y: screenFrame.maxY - size.height,
            width: size.width, height: size.height
        )
    }

    /// Unlike `CGRect.contains`, includes the far edges: the pointer's y can equal the screen's `maxY`.
    public static func contains(_ rect: CGRect, _ point: CGPoint) -> Bool {
        point.x >= rect.minX && point.x <= rect.maxX && point.y >= rect.minY && point.y <= rect.maxY
    }
}

public struct HoverState: Sendable {
    public static let openDelay: TimeInterval = 0.08
    public static let closeDelay: TimeInterval = 0.25

    public private(set) var isOpen = false
    private var since: TimeInterval?

    public init() {}

    /// A state change is waiting for its delay to pass.
    public var isPending: Bool { since != nil }

    /// Returns true when `isOpen` changed.
    @discardableResult
    public mutating func update(inHotZone: Bool, inPanel: Bool, at now: TimeInterval) -> Bool {
        let wantsChange = isOpen ? !(inHotZone || inPanel) : inHotZone
        guard wantsChange else {
            since = nil
            return false
        }
        let start = since ?? now
        since = start
        guard now - start >= (isOpen ? Self.closeDelay : Self.openDelay) else { return false }
        isOpen.toggle()
        since = nil
        return true
    }
}
