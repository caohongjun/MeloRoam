import Foundation
import CoreGraphics

/// Dimensions in the current window's safe content area, independent of device model.
public struct PlaybackColumns: Equatable, Sendable {
    public let leading: CGFloat
    public let gap: CGFloat
    public let trailing: CGFloat

    public init?(width: CGFloat, height: CGFloat, regular: Bool, division: CGRect? = nil) {
        guard height >= 480 else { return nil }
        if let division, division.height > division.width,
            division.minX >= 270, width - division.maxX >= 270 {
            leading = division.minX
            gap = division.width
            trailing = width - division.maxX
        } else {
            guard regular, width >= 620 else { return nil }
            let content = min(width, 1120)
            gap = content < 700 ? 12 : 28
            leading = (content - gap) / 2
            trailing = leading
        }
    }
}

/// Coordinates are relative to the safe content rectangle, including division margins.
public struct TabletopLayout: Equatable, Sendable {
    public let upper: CGFloat
    public let gap: CGFloat
    public let lower: CGFloat

    public init?(height: CGFloat, division: CGRect?) {
        guard let fold = division, fold.width > fold.height, fold.minY > 0,
              fold.maxY < height else { return nil }
        upper = fold.minY
        gap = fold.height
        lower = height - fold.maxY
    }
}
