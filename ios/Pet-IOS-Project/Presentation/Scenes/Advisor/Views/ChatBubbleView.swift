//
//  ChatBubbleView.swift
//  Pet-IOS-Project
//

import SwiftUI

struct ChatBubble: View {
    let message: ChatMessage

    var body: some View {
        HStack {
            if message.isUser { Spacer(minLength: 60) }

            VStack(alignment: message.isUser ? .trailing : .leading, spacing: 4) {
                Text(message.content)
                    .font(.body)
                    .foregroundColor(message.isUser ? Color(hex: "#000000") : .white)
                    .padding(12)
                    .background(message.isUser ? Color(hex: "#D0D0D0") : Color(hex: "#181818"))
                    .cornerRadius(16)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(message.isUser ? Color.clear : Color(hex: "#383838"), lineWidth: 1)
                    )

                Text(message.timestamp, format: .dateTime.hour().minute())
                    .font(.caption2)
                    .foregroundColor(Color(hex: "#A8A8A8"))
            }

            if !message.isUser { Spacer(minLength: 60) }
        }
    }
}
