import SwiftUI

extension MetadataCellVisualState {
    var displayColor: Color {
        switch self {
        case .filled: .green
        case .emptyOptional: .secondary
        case .emptyRequired: .orange
        case .invalid: .red
        case .notApplicable: .gray
        case .locked: .indigo
        case .waitingToSync: .blue
        case .syncConflict: .red
        }
    }

    var fillColor: Color {
        switch self {
        case .filled: Color.green.opacity(0.16)
        case .emptyOptional: Color.secondary.opacity(0.06)
        case .emptyRequired: Color.orange.opacity(0.22)
        case .invalid: Color.red.opacity(0.22)
        case .notApplicable: Color.gray.opacity(0.16)
        case .locked: Color.indigo.opacity(0.14)
        case .waitingToSync: Color.blue.opacity(0.18)
        case .syncConflict: Color.red.opacity(0.28)
        }
    }

    var symbolName: String {
        switch self {
        case .filled: "checkmark.circle.fill"
        case .emptyOptional: "circle.dotted"
        case .emptyRequired: "exclamationmark.circle.fill"
        case .invalid: "xmark.octagon.fill"
        case .notApplicable: "minus.circle.fill"
        case .locked: "lock.fill"
        case .waitingToSync: "arrow.triangle.2.circlepath.circle.fill"
        case .syncConflict: "exclamationmark.triangle.fill"
        }
    }

    var shortGlyph: String {
        switch self {
        case .filled: "✓"
        case .emptyOptional: "·"
        case .emptyRequired: "!"
        case .invalid: "×"
        case .notApplicable: "-"
        case .locked: "L"
        case .waitingToSync: "↻"
        case .syncConflict: "▲"
        }
    }

    var label: String {
        switch self {
        case .filled: "Filled"
        case .emptyOptional: "Empty"
        case .emptyRequired: "Required"
        case .invalid: "Invalid"
        case .notApplicable: "N/A"
        case .locked: "Locked"
        case .waitingToSync: "Waiting to sync"
        case .syncConflict: "Sync conflict"
        }
    }
}
