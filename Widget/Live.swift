import SwiftUI
import ActivityKit
import WidgetKit

@main
struct RideLive: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: Trip.self) { c in
            HStack(spacing: 16) {
                Image(systemName: c.isStale ? "location.slash" : c.state.arrow)
                    .font(.largeTitle).foregroundStyle(.mint)
                VStack(alignment: .leading) {
                    Text(c.isStale ? "Waiting for update" : c.state.distance).font(.title2.bold())
                    Text(c.isStale ? "Open RideNav" : c.state.instruction).lineLimit(2)
                    Text("RideNav · " + (c.isStale ? "GPS" : c.state.footer)).font(.caption).foregroundStyle(.mint)
                }
                Spacer()
            }.padding().foregroundStyle(.white).activityBackgroundTint(.black)
        } dynamicIsland: { c in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: c.isStale ? "location.slash" : c.state.arrow).foregroundStyle(.mint)
                }
                DynamicIslandExpandedRegion(.trailing) { Text(c.isStale ? "GPS?" : c.state.distance).bold() }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack {
                        Text(c.isStale ? "Open RideNav to refresh" : c.state.instruction).lineLimit(2)
                        if !c.isStale { Text(c.state.footer).font(.caption).foregroundStyle(.mint) }
                    }
                }
            } compactLeading: {
                Image(systemName: c.isStale ? "location.slash" : c.state.arrow).foregroundStyle(.mint)
            } compactTrailing: {
                Text(c.isStale ? "—" : c.state.distance).font(.caption.bold()).minimumScaleFactor(0.6)
            } minimal: {
                Image(systemName: c.isStale ? "location.slash" : c.state.arrow)
            }
        }
    }
}
