//
//  FinanceWidget.swift
//  FinanceWidget
//
//  Home/Lock Screen widget: how much you can spend today.
//

import WidgetKit
import SwiftUI

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(SnapshotEntry(date: Date(), snapshot: context.isPreview ? .placeholder : WidgetSnapshotStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let entry = SnapshotEntry(date: Date(), snapshot: WidgetSnapshotStore.load())
        // The app pushes fresh data and reloads timelines itself; this is only a safety refresh.
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date().addingTimeInterval(1800)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

struct FinanceWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    private var amountText: String {
        guard let s = entry.snapshot else { return "—" }
        return s.dailyAllowance.formatted(.number.precision(.fractionLength(0)))
    }

    var body: some View {
        switch family {
        case .accessoryCircular:
            VStack(spacing: 0) {
                Text(amountText).font(.headline).minimumScaleFactor(0.5)
                Text(entry.snapshot?.currency ?? "").font(.caption2)
            }
        case .accessoryRectangular:
            VStack(alignment: .leading) {
                Text("Safe to spend today").font(.caption2)
                Text("\(amountText) \(entry.snapshot?.currency ?? "")").font(.headline)
            }
        case .systemMedium:
            medium
        default:
            small
        }
    }

    @ViewBuilder
    private var small: some View {
        if let s = entry.snapshot {
            VStack(alignment: .leading, spacing: 4) {
                Text("Safe to spend today").font(.caption).foregroundStyle(.secondary)
                Text(amountText).font(.system(size: 34, weight: .bold, design: .rounded)).minimumScaleFactor(0.6)
                Text(s.currency).font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text("\(s.daysLeft) days left").font(.caption2).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Text("Open the app to set up your budget").font(.footnote).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var medium: some View {
        if let s = entry.snapshot {
            HStack(alignment: .top, spacing: 16) {
                small
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(s.remainingPool.formatted(.number.precision(.fractionLength(0)))) \(s.currency) left this month")
                        .font(.footnote)
                    if let goal = s.goalName, let progress = s.goalProgress {
                        Text(goal).font(.caption).foregroundStyle(.secondary)
                        ProgressView(value: min(max(progress, 0), 1))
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
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Daily allowance")
        .description("How much you can safely spend today.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}
