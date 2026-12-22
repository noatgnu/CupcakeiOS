import SwiftUI
#if os(iOS)
import UIKit
#endif

private struct AccessibleInlineFieldModifier: ViewModifier {
    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .textFieldStyle(.plain)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator, lineWidth: 0.75))
        #else
        content
            .textFieldStyle(.roundedBorder)
        #endif
    }
}

extension View {
    func accessibleInlineFieldStyle() -> some View {
        modifier(AccessibleInlineFieldModifier())
    }
}
