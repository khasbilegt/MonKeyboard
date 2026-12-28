/// Decides whether the keyboard is drawn light or dark.
///
/// iOS reports the theme twice: the text field's keyboard appearance (light,
/// dark, or "default") and the interface style of the keyboard's own view.
/// Either can go stale while the keyboard is open. On iOS 27 the field's value
/// settles to a fixed light or dark as the keyboard opens and stays there when
/// the phone changes theme, while the view's style follows; right after opening
/// it is the view's style that lags. So the one that changed last is right.
public struct ThemeTracker {
    public enum Theme: Sendable {
        case light, dark
    }

    private var lastField: Theme?
    private var lastView: Theme?
    private var theme: Theme = .light

    public init() {}

    /// - Parameters:
    ///   - field: what the text field asks for; nil for "default".
    ///   - view: the interface style of the keyboard's view.
    public mutating func resolve(field: Theme?, view: Theme) -> Theme {
        if lastView == nil || field != lastField {
            theme = field ?? view
        } else if view != lastView {
            theme = view
        }
        lastField = field
        lastView = view
        return theme
    }
}
