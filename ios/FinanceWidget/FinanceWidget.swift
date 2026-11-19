// Home and Lock Screen widget: safe to spend today.

import WidgetKit
import SwiftUI

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
    /// Snapshot is from an earlier day.
    var isOutdated: Bool = false
}

struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(SnapshotEntry(date: Date(), snapshot: context.isPreview ? .placeholder : WidgetSnapshotStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let now = Date()
        let snapshot = WidgetSnapshotStore.load()
        var entries = [SnapshotEntry(date: now, snapshot: snapshot,
                                     isOutdated: snapshot.map { !$0.isCurrent(at: now) } ?? false)]
        // At (Kyiv) midnight yesterday's daily figure stops being true even if nothing reloads us.
        if let snapshot, snapshot.isCurrent(at: now) {
            entries.append(SnapshotEntry(date: snapshot.expiresAt(), snapshot: snapshot, isOutdated: true))
        }
        // The app pushes fresh data and reloads timelines itself; this is only a safety refresh.
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: now) ?? now.addingTimeInterval(1800)
        completion(Timeline(entries: entries, policy: .after(next)))
    }
}

struct FinanceWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    private var amountText: String {
        guard let s = entry.snapshot, !entry.isOutdated else { return "—" }
        return Self.money(s.dailyAllowance, s.currency)
    }

    /// Same look as the app ("3 530 ₴"), whole hryvnias to fit the widget.
    static func money(_ value: Double, _ currency: String) -> String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = currency
        f.locale = Locale(identifier: currency == "UAH" ? "uk_UA" : "en_US")
        f.maximumFractionDigits = 0
        return f.string(from: NSNumber(value: value)) ?? "\(Int(value)) \(currency)"
    }

    var body: some View {
        switch family {
        case .accessoryCircular:
            VStack(spacing: 0) {
                // Lock Screen: redacted while the device is locked.
                Text(amountText).font(.headline).minimumScaleFactor(0.5).privacySensitive()
            }
        case .accessoryRectangular:
            VStack(alignment: .leading) {
                Text("Safe to spend today").font(.caption2)
                Text(amountText).font(.headline).privacySensitive()
            }
        case .systemMedium:
            medium
        default:
            small
        }
    }

    @ViewBuilder
    private var small: some View {
        if entry.snapshot != nil, entry.isOutdated {
            VStack(alignment: .leading, spacing: 4) {
                Text("Safe to spend today").font(.caption).foregroundStyle(.white.opacity(0.7))
                Text("No up-to-date figures. Open the app to refresh.").font(.footnote).foregroundStyle(.white.opacity(0.7))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if let s = entry.snapshot {
            VStack(alignment: .leading, spacing: 4) {
                Text("Safe to spend today").font(.caption).foregroundStyle(.white.opacity(0.7))
                Text(amountText).font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.5).lineLimit(1)
                Text("After bills and goals").font(.caption2).foregroundStyle(.white.opacity(0.7))
                Spacer(minLength: 0)
                Text("\(s.daysLeft) days left").font(.caption2).foregroundStyle(.white.opacity(0.7))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Text("Open the app to set up your budget").font(.footnote).foregroundStyle(.white.opacity(0.7))
        }
    }

    @ViewBuilder
    private var medium: some View {
        if let s = entry.snapshot, !entry.isOutdated {
            HStack(alignment: .top, spacing: 16) {
                small
                VStack(alignment: .leading, spacing: 6) {
                    Text("Left this month: \(Self.money(s.remainingPool, s.currency))")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                    if let goal = s.goalName, let progress = s.goalProgress {
                        Text(goal).font(.caption).foregroundStyle(.white.opacity(0.7))
                        ProgressView(value: min(max(progress, 0), 1))
                            .tint(.white)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            small
        }
    }
}

struct FinanceWidget: Widget {
    let kind = "FinanceWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SnapshotProvider()) { entry in
            FinanceWidgetEntryView(entry: entry)
                .containerBackground(for: .widget) {
                    // Burgundy card, as the hero card on the Dashboard.
                    LinearGradient(
                        colors: [Color(red: 0x5C / 255, green: 0x12 / 255, blue: 0x22 / 255),
                                 Color(red: 0x2A / 255, green: 0x0D / 255, blue: 0x14 / 255)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
        }
        .configurationDisplayName("Daily allowance")
        .description("How much you can safely spend today.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}
