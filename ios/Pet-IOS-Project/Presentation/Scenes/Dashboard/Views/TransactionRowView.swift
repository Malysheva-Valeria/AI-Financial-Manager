//
//  TransactionRowView.swift
//  Pet-IOS-Project
//

import SwiftUI

struct TransactionRowView: View {
    let transaction: Transaction

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(Color(hex: transaction.type == .income ? "#505050" : "#303030"))
                .frame(width: 44, height: 44)
                .overlay(
                    Image(systemName: transaction.source.iconName)
                        .foregroundColor(Color(hex: transaction.type == .income ? "#B0B0B0" : "#808080"))
                        .font(.callout)
                )

            VStack(alignment: .leading, spacing: 4) {
                Text(transaction.description ?? transaction.category.displayName)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.white)
                    .lineLimit(1)

                Text(transaction.transactionDate, style: .date)
                    .font(.caption)
                    .foregroundColor(Color(hex: "#A8A8A8"))
            }

            Spacer()

            Text((transaction.type == .income ? "+" : "−") + transaction.amount.formatted)
                .font(.subheadline)
                .fontWeight(.bold)
                .foregroundColor(Color(hex: transaction.type == .income ? "#B0B0B0" : "#808080"))
        }
        .padding(.vertical, 4)
    }
}
