import ActivityKit
import Foundation

struct Trip: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var arrow: String
        var distance: String
        var instruction: String
        var footer: String
    }
    var started: Date
}
