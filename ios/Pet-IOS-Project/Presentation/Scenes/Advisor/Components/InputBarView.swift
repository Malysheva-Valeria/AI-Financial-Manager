//
//  InputBarView.swift
//  Pet-IOS-Project
//

import SwiftUI

struct InputBarView: View {
    @Binding var text: String
    var isDisabled: Bool = false
    var onSend: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            TextField("Ask me anything...", text: $text, axis: .vertical)
                .lineLimit(1...4)
                .padding(12)
                .background(Color(hex: "#202020"))
                .foregroundColor(.white)
                .cornerRadius(20)
                .overlay(
                    RoundedRectangle(cornerRadius: 20)
                        .stroke(Color(hex: "#383838"), lineWidth: 1)
                )

            Button(action: onSend) {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.title2)
                    .foregroundColor(text.isEmpty || isDisabled ? Color(hex: "#606060") : Color(hex: "#D0D0D0"))
            }
            .disabled(text.isEmpty || isDisabled)
        }
        .padding()
        .background(Color(hex: "#181818"))
    }
}
