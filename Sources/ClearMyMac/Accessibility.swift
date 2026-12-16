import AppKit
import SwiftUI

// MARK: - Accessible rows
//
// Most result lists in ClearMyMac are custom glass rows (HStack + GlassCheck +
// `.onTapGesture`) rather than native controls, so VoiceOver saw them as loose
// text and the keyboard could not reach them. `accessibleRow` turns each row
// into one VoiceOver element with a button trait, a localized Selected / Not
// selected value and a default action, and makes it keyboard-focusable so
// Tab (with Keyboard Navigation on) / Space / Return work without a mouse.

extension View {
    /// Makes a tappable row a single accessible, keyboard-operable element.
    ///
    /// - Parameters:
    ///   - selected: The row's checkbox state, or `nil` when the row has none.
    ///   - toggle: An optional secondary "select" action for rows whose primary
    ///     action is something else (e.g. opening a folder). Space runs it,
    ///     and VoiceOver exposes it as a named action.
    ///   - action: The row's primary action (Return / VoiceOver default action
    ///     / click). When `toggle` is nil, Space runs it too.
    func accessibleRow(
        selected: Bool?,
        toggle: (() -> Void)? = nil,
        action: @escaping () -> Void
    ) -> some View {
        modifier(AccessibleRowModifier(selected: selected, toggle: toggle, action: action))
    }
}

struct AccessibleRowModifier: ViewModifier {
    let selected: Bool?
    let toggle: (() -> Void)?
    let action: () -> Void

    @FocusState private var focused: Bool
    @Environment(\.activeSection) private var section
    @Environment(\.colorSchemeContrast) private var contrast

    private var valueText: String {
        guard let selected else { return "" }
        return AppLocalizer.shared.tr(selected ? "Selected" : "Not selected")
    }

    private var toggleName: String {
        AppLocalizer.shared.tr(selected == true ? "Deselect" : "Select")
    }

    func body(content: Content) -> some View {
        content
            .onTapGesture { action() }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(selected == true ? [.isButton, .isSelected] : .isButton)
            .accessibilityValue(Text(verbatim: valueText))
            .accessibilityAction { action() }
            .accessibilityAction(named: Text(verbatim: toggleName)) { (toggle ?? action)() }
            .focusable(interactions: .activate)
            .focused($focused)
            .focusEffectDisabled()
            .onKeyPress(.space) {
                (toggle ?? action)()
                return .handled
            }
            .onKeyPress(.return) {
                action()
                return .handled
            }
            .overlay {
                if focused {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(
                            contrast == .increased ? Color.white : section.glow,
                            lineWidth: contrast == .increased ? 2.5 : 2
                        )
                        .allowsHitTesting(false)
                }
            }
    }
}
