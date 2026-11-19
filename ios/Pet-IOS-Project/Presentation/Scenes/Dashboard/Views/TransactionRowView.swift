import SwiftUI

struct TransactionRowView: View {
    let transaction: Transaction

    var body: some View {
        HStack(spacing: 12) {
            TransactionIcon(transaction: transaction, size: 42)

            VStack(alignment: .leading, spacing: 4) {
                Text(transaction.displayTitle)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.white)
                    .lineLimit(1)

                Text(transaction.transactionDate, style: .date)
                    .font(.caption)
                    .foregroundColor(Color.appTextSecondary)
            }

            Spacer()

            Text(transaction.signedDisplayAmount)
                .font(.subheadline)
                .fontWeight(.bold)
                .monospacedDigit()
                .foregroundColor(transaction.type == .income ? .appSuccess : .white)
        }
        .padding(.vertical, 4)
    }
}
