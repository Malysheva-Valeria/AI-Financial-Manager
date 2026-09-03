//
//  CategoryProgressView.swift
//  Pet-IOS-Project
//
//  Budget Category Progress Component
//

import SwiftUI

struct CategoryProgressView: View {
    let category: BudgetCategory
    let allocated: Decimal
    let spent: Decimal
    
    var progress: Double {
        guard allocated > 0 else { return 0 }
        return min(Double(truncating: spent as NSDecimalNumber) / Double(truncating: allocated as NSDecimalNumber), 1.0)
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: category.iconName)
                Text(category.displayName)
                    .font(.headline)
                Spacer()
                Text("\(Int(progress * 100))%")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            
            ProgressView(value: progress)
                .tint(progress > 1.0 ? .red : .blue)
            
            HStack {
                Text("Spent: \(spent.formatted())")
                    .font(.caption)
                Spacer()
                Text("Budget: \(allocated.formatted())")
                    .font(.caption)
            }
            .foregroundColor(.secondary)
        }
        .padding()
        .background(Color.gray.opacity(0.1))
        .cornerRadius(12)
    }
}
