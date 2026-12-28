import SwiftUI
import WidgetKit

private struct LauncherEntry: TimelineEntry {
    let date = Date()
}

// This is a launcher only. No playback status, metadata or Bluetooth
// connection is shared with the complication or renewed in the background.
private struct LauncherProvider: TimelineProvider {
    func placeholder(in context: Context) -> LauncherEntry { LauncherEntry() }
    func getSnapshot(in context: Context, completion: @escaping (LauncherEntry) -> Void) {
        completion(LauncherEntry())
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<LauncherEntry>) -> Void) {
        completion(Timeline(entries: [LauncherEntry()], policy: .never))
    }
}

private struct LauncherView: View {
    @Environment(\.widgetFamily) private var family
    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                Label("DAP", systemImage: "headphones")
            case .accessoryRectangular:
                Label("DAP Remote", systemImage: "playpause.fill").font(.headline)
            default:
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: "headphones").font(.title3).widgetAccentable()
                }
            }
        }
        .containerBackground(for: .widget) { Color.clear }
        .accessibilityLabel("Open DAP Remote")
    }
}

@main
struct DXWatchLauncher: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DXWatchLauncher", provider: LauncherProvider()) { _ in
            LauncherView()
        }
        .configurationDisplayName("DAP Remote")
        .description("Open your player controls.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}
