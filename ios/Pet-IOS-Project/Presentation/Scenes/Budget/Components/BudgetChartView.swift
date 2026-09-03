//
//  BudgetChartView.swift
//  Pet-IOS-Project
//
//  Budget Chart Component
//

import SwiftUI

struct BudgetChartView: View {
    let needs: Decimal
    let wants: Decimal
    let savings: Decimal
    
    var body: some View {
        HStack(spacing: 0) {
            Rectangle()
                .fill(Color.needsColor)
                .frame(width: CGFloat(Double(truncating: needs as NSDecimalNumber)))
            
            Rectangle()
                .fill(Color.wantsColor)
                .frame(width: CGFloat(Double(truncating: wants as NSDecimalNumber)))
            
            Rectangle()
                .fill(Color.savingsColor)
                .frame(width: CGFloat(Double(truncating: savings as NSDecimalNumber)))
        }
        .frame(height: 20)
        .cornerRadius(10)
    }
}
