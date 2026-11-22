/// The Dock icon the user picks in Settings > General.
public enum AppIconStyle: String, CaseIterable, Sendable {
    case standard = "default", dark, tinted

    /// Reads the stored setting; anything unknown is the default icon.
    public init(stored: String?) {
        self = stored.flatMap(AppIconStyle.init(rawValue:)) ?? .standard
    }

    public var title: String {
        switch self {
        case .standard: "Default"
        case .dark: "Dark"
        case .tinted: "Tinted"
        }
    }

    /// The image in App/Resources, or nil for the bundle's own icon.
    public var resource: String? {
        switch self {
        case .standard: nil
        case .dark: "AppIcon-Dark.png"
        case .tinted: "AppIcon-Tinted.png"
        }
    }
}
