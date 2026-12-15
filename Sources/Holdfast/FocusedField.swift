import ApplicationServices

/// A snapshot of the text field that has focus, read through Accessibility.
/// Many apps expose little or nothing, so every read can come back empty.
struct FocusedField {
    let element: AXUIElement
    let text: String
    let selection: CFRange

    /// Nil unless the field clearly reports both its text and its cursor position.
    static func current() -> FocusedField? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.1)
        guard let value = copy(kAXFocusedUIElementAttribute, of: system),
            CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        return read(value as! AXUIElement)
    }

    func reread() -> FocusedField? { Self.read(element) }

    private static func read(_ element: AXUIElement) -> FocusedField? {
        AXUIElementSetMessagingTimeout(element, 0.1)
        guard let role = copy(kAXRoleAttribute, of: element) as? String,
            [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(role),
            let text = copy(kAXValueAttribute, of: element) as? String,
            let rangeValue = copy(kAXSelectedTextRangeAttribute, of: element),
            CFGetTypeID(rangeValue) == AXValueGetTypeID()
        else { return nil }
        var range = CFRange()
        guard AXValueGetValue(rangeValue as! AXValue, .cfRange, &range) else { return nil }
        return FocusedField(element: element, text: text, selection: range)
    }

    private static func copy(_ attribute: String, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value
    }
}

extension FocusedField {
    func isUnchanged(from other: FocusedField) -> Bool {
        text == other.text && selection.location == other.selection.location
            && selection.length == other.selection.length
    }
}
