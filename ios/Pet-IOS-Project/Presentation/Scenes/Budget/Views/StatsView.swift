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
                            Text(error).font(.footnote).foregroundColor(.red)
                        }

                        if viewModel.isLoading && viewModel.summary == nil {
                            ProgressView().tint(.appAccent).padding(.top, 40)
                        } else if let summary = viewModel.summary, viewModel.hasData {
                            totals(summary)
                            categories(summary)
                            dailyChart(summary)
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
            Spacer()
            Text(viewModel.month.formatted(.dateTime.month(.wide).year()))
                .font(.headline).foregroundColor(.white)
            Spacer()
            Button { Task { await viewModel.nextMonth() } } label: { Image(systemName: "chevron.right") }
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
            Text(value.formatted(.number.precision(.fractionLength(0))))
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
            .frame(height: 160)
        }
    }

    private var historySection: some View {
        card {
            Text("Budget history".localized).font(.headline).foregroundColor(.white)
            ForEach(viewModel.history) { item in
                HStack {
                    Text(String(item.periodStart.prefix(7))).foregroundColor(.appTextSecondary)
                    Spacer()
                    Text("\(item.monthlyIncome.formatted(.number.precision(.fractionLength(0)))) \(item.currency)")
                        .foregroundColor(.white)
                }
                .font(.subheadline)
            }
        }
    }
}
