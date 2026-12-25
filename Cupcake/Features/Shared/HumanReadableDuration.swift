import CupcakeWatchShared
import Foundation

enum HumanReadableDuration {
    static func format(seconds: Int) -> String {
        CupcakeDuration.compact(seconds)
    }
}
