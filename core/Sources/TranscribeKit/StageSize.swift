import Foundation

/// SPEC.md "Window sizes": the parts of the stage (the window less the sidebar and the key row) for its width and height.
public struct StageSize: Equatable, Sendable {
    public let width, height: Double

    public init(width: Double, height: Double) { (self.width, self.height) = (width, height) }

    public var small: Bool { width < 1010 }
    public var paper: Double { small ? width - 74 : min(960, width - 314, 736 + (width - 1050) * 0.6) }
    /// Beside the display: the microphone or the file's disc.
    public var beside: Double { small ? 230 : width - paper - 20 }
    /// The display's width; it stands 20 from the stage's left and top.
    public var display: Double { width - beside - 20 }
    public var displayHeight: Double { height - 37 }
    /// k: the microphone is 0.74 k, the file's disc 0.47 k.
    public var scale: Double { min(height / 680, beside / 294) }
    /// Where the microphone and the file's disc stand, from the stage's left.
    public var besideMiddle: Double { 20 + display + beside / 2 - 4 }
    /// Where the file's disc stands, from the stage's top: the display's middle, to the point as the three boards place it (half to even).
    public var discMiddle: Double { (20 + displayHeight / 2).rounded(.toNearestOrEven) }
}
