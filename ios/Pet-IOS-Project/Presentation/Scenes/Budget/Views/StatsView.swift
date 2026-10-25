//
//  StatsView.swift
//  Pet-IOS-Project
//
//  Monthly spending statistics: totals, 50/30/20 breakdown, daily chart, budget history.
//

import SwiftUI
import Charts

struct StatsView: View {
    @StateObject private var viewModel = StatsViewModel()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Color.appBackground.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        monthSwitcher

                        if let error = viewModel.errorMessage {
                            InlineErrorBanner(message: error) { await viewModel.retrySummary() }
                        }

                        if viewModel.isLoading && viewModel.summary == nil {
                            ProgressView().tint(.appAccent).padding(.top, 40)
                        } else if let summary = viewModel.summary, viewModel.hasData {
                            VStack(spacing: 16) {
                                totals(summary)
                                categories(summary)
                                dailyChart(summary)
                            }
                            .opacity(viewModel.isLoadingMonth ? 0.4 : 1)
                        } else if viewModel.isLoadingMonth {
                            ProgressView().tint(.appAccent).padding(.top, 40)
                        } else if viewModel.errorMessage == nil {
                            Text("No transactions this month.".localized)
                                .foregroundColor(.appTextSecondary)
                                .padding(.top, 40)
                        }

                        if !viewModel.history.isEmpty {
                            historySection
                        }
                    }
                    .padding()
                }
            }
            .navigationTitle("Statistics".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.appSurface, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close".localized) { dismiss() }.tint(.appAccent)
                }
            }
        }
        .task { await viewModel.load() }
    }

    // MARK: Formatting

    /// Same currency format as the rest of the app ("245,00 ₴"), instead of a bare "245".
    static func money(_ value: Double, currency: String = "UAH") -> String {
        Money(amount: Decimal(string: String(format: "%.2f", value)) ?? 0, currency: currency).formatted
    }

    /// "Жовтень 2026 р." — the standalone month name is lowercase in Ukrainian formatting.
    static func monthTitle(_ date: Date) -> String {
        let text = date.formatted(.dateTime.month(.wide).year())
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// "2026-10-01" → "Жовтень 2026 р."
    static func periodTitle(_ isoDay: String) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        guard let date = f.date(from: String(isoDay.prefix(10))) else { return String(isoDay.prefix(7)) }
        return monthTitle(date)
    }

    // MARK: Pieces

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10, content: content)
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.appSurface)
            .cornerRadius(16)
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.appBorder, lineWidth: 1))
    }

    private var monthSwitcher: some View {
        HStack {
            Button { Task { await viewModel.previousMonth() } } label: { Image(systemName: "chevron.left") }
                .accessibilityLabel("Previous month".localized)
            Spacer()
            HStack(spacing: 8) {
                Text(Self.monthTitle(viewModel.month))
                    .font(.headline).foregroundColor(.white)
                if viewModel.isLoadingMonth {
                    ProgressView().controlSize(.small).tint(.appAccent)
                        .accessibilityLabel("Loading".localized)
                }
            }
            Spacer()
            Button { Task { await viewModel.nextMonth() } } label: { Image(systemName: "chevron.right") }
                .accessibilityLabel("Next month".localized)
                .disabled(!viewModel.canGoForward)
        }
        .tint(.appAccent)
    }

    private func totals(_ s: SpendingSummary) -> some View {
        card {
            row("Income".localized, s.totalIncome)
            row("Expenses".localized, s.totalExpense)
            Divider().background(Color.appBorder)
            row("Net".localized, s.net, emphasized: true)
        }
    }

    private func row(_ label: String, _ value: Double, emphasized: Bool = false) -> some View {
        HStack {
            Text(label).foregroundColor(.appTextSecondary)
            Spacer()
            Text(Self.money(value))
                .foregroundColor(.white)
                .fontWeight(emphasized ? .bold : .regular)
        }
        .font(.subheadline)
    }

    private func categories(_ s: SpendingSummary) -> some View {
        let items: [(String, Double)] = [
            ("Needs".localized, s.needs), ("Wants".localized, s.wants), ("Savings".localized, s.savings),
        ].filter { $0.1 > 0 }
        return card {
            Text("Where the money went".localized).font(.headline).foregroundColor(.white)
            if items.isEmpty {
                Text("No expenses yet.".localized).font(.footnote).foregroundColor(.appTextSecondary)
            } else {
                Chart(items, id: \.0) { item in
                    SectorMark(angle: .value("Amount", item.1), innerRadius: .ratio(0.6), angularInset: 2)
                        .foregroundStyle(by: .value("Category", item.0))
                }
                .frame(height: 180)
                .chartForegroundStyleScale(range: [Color(hex: "#909090"), Color(hex: "#C0C0C0"), Color(hex: "#E8E8E8")])
            }
        }
    }

    private func dailyChart(_ s: SpendingSummary) -> some View {
        card {
            Text("Daily expenses".localized).font(.headline).foregroundColor(.white)
            Chart(s.daily) { day in
                BarMark(
                    x: .value("Day", String(day.date.suffix(2))),
                    y: .value("Amount", day.amount)
                )
                .foregroundStyle(Color.appAccent)
            }
            // With a bar for every day the labels collapsed into "…": label the 1st and every 5th.
            .chartXAxis {
                AxisMarks(values: s.daily.map { String($0.date.suffix(2)) }
                    .filter { Int($0).map { $0 == 1 || $0 % 5 == 0 } ?? false })
            }
            .frame(height: 160)
        }
    }

    private var historySection: some View {
        card {
            Text("Budget history".localized).font(.headline).foregroundColor(.white)
            ForEach(viewModel.history) { item in
                HStack {
                    Text(Self.periodTitle(item.periodStart)).foregroundColor(.appTextSecondary)
                    Spacer()
                    Text(Self.money(item.monthlyIncome, currency: item.currency))
                        .foregroundColor(.white)
                }
                .font(.subheadline)
            }
        }
    }
}
