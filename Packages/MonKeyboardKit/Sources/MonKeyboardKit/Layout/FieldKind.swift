#if canImport(UIKit)
import UIKit
#else
import Foundation
#endif

/// What the host text field says it expects, reduced to the one thing the
/// keyboard does with it: which few characters the number pad offers above its
/// digits, in the suggestion bar's place. Fields only *declare* this (keyboard
/// type, content type), and many declare nothing, so plain text is the
/// fallback and gets the general-purpose set.
public enum FieldKind: String, Equatable, Sendable, CaseIterable {
    case text
    case digits
    case decimal
    case phone

    /// At most four, in the order they sit on the strip. Empty means no strip:
    /// the pad's keys take the whole height.
    public var numpadSymbols: [String] {
        switch self {
        case .text: [".", ",", "+", "-"]
        case .digits: []
        case .decimal: [".", ","]
        case .phone: ["+", "-", "(", ")"]
        }
    }
}

#if canImport(UIKit)
extension FieldKind {
    /// Whether the field takes emoji: not addresses, URLs or ASCII-only
    /// fields, where the system keyboard leaves its emoji key out too.
    public static func acceptsEmoji(keyboardType: UIKeyboardType?) -> Bool {
        switch keyboardType ?? .default {
        case .URL, .emailAddress, .asciiCapable, .asciiCapableNumberPad,
             .numberPad, .decimalPad, .phonePad, .namePhonePad:
            false
        default:
            true
        }
    }

    /// The content type is the finer hint, so it decides first; the keyboard
    /// type covers fields that only set that. Phone-pad fields never reach a
    /// custom keyboard (iOS always shows its own there), but a plain field
    /// marked as a phone number does.
    public init(keyboardType: UIKeyboardType?, contentType: UITextContentType?) {
        switch contentType {
        case .telephoneNumber?:
            self = .phone
            return
        case .oneTimeCode?, .creditCardNumber?, .creditCardSecurityCode?, .postalCode?:
            self = .digits
            return
        default:
            break
        }
        switch keyboardType ?? .default {
        case .numberPad, .asciiCapableNumberPad: self = .digits
        case .decimalPad: self = .decimal
        case .phonePad, .namePhonePad: self = .phone
        default: self = .text
        }
    }
}
#endif
