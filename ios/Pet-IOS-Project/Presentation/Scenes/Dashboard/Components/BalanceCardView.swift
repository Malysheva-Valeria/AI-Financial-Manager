//
//  BalanceCardView.swift
//  Pet-IOS-Project
//

import SwiftUI

struct BalanceCardView: View {
    let totalIncome: Money
    let totalExpenses: Money

    var balance: Money { totalIncome - totalExpenses }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("Monthly Balance")
                    .font(.subheadline)
                    .foregroundColor(Color(hex: "#A8A8A8"))
                Spacer()
                Image(systemName: "scalemass.fill")
                    .font(.system(size: 24))
                    .foregroundColor(Color(hex: "#D0D0D0"))
            }

            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(balance.formatted)
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                    .foregroundColor(balance.isPositive ? .white : Color(hex: "#FF6B6B"))
            }

            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Label(totalIncome.formatted, systemImage: "arrow.up.circle.fill")
                        .font(.caption)
                        .foregroundColor(Color(hex: "#B0B0B0"))
                    Text("Income")
                        .font(.caption2)
                        .foregroundColor(Color(hex: "#707070"))
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Label(totalExpenses.formatted, systemImage: "arrow.down.circle.fill")
                        .font(.caption)
                        .foregroundColor(Color(hex: "#808080"))
                    Text("Expenses")
                        .font(.caption2)
                        .foregroundColor(Color(hex: "#707070"))
                }
            }
        }
        .padding(20)
        .background(Color(hex: "#181818"))
        .cornerRadius(16)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color(hex: "#383838"), lineWidth: 1)
        )
    }
}
