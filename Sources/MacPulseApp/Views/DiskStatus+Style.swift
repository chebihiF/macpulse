import MacPulseCore
import SwiftUI

/// Le niveau est dit par une icône et un mot, la couleur ne fait que compléter.
extension DiskStatus {
    var label: String {
        switch self {
        case .healthy: Texts.healthy
        case .warning: Texts.warning
        case .critical: Texts.critical
        }
    }

    var symbol: String {
        switch self {
        case .healthy: "checkmark.circle"
        case .warning: "exclamationmark.circle"
        case .critical: "exclamationmark.triangle"
        }
    }

    var color: Color {
        switch self {
        case .healthy: .green
        case .warning: .orange
        case .critical: .red
        }
    }
}
