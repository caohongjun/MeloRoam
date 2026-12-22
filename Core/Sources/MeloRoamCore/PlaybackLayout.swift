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

extension PlaybackColumns {
    private init(leading: CGFloat, gap: CGFloat, trailing: CGFloat) {
        self.leading = leading
        self.gap = gap
        self.trailing = trailing
    }

    public static func landscape(width: CGFloat, height: CGFloat, compactHeight: Bool) -> PlaybackColumns? {
        guard width >= 480, width > height, compactHeight || height < 480 else { return nil }
        // Keep room for all five transport targets even in a narrow safe area.
        let content = min(980, width)
        let gap: CGFloat = content < 600 ? 8 : 20
        let controls = max(260, (content - gap) * 0.54)
        return PlaybackColumns(leading: content - controls - gap, gap: gap, trailing: controls)
    }
}
