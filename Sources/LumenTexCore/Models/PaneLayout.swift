public enum PaneLayout: String {
    case sourceLeft, previewLeft, sourceTop, previewTop

    public var sideBySide: Bool { self == .sourceLeft || self == .previewLeft }
    public var previewFirst: Bool { self == .previewLeft || self == .previewTop }

    public func next(sideBySide: Bool) -> Self {
        if sideBySide { return self == .sourceLeft ? .previewLeft : .sourceLeft }
        return self == .sourceTop ? .previewTop : .sourceTop
    }
}
