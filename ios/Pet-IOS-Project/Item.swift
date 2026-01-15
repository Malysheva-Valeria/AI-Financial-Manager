//
//  Item.swift
//  Pet-IOS-Project
//
//  Created by Валерія Малишева on 15.01.2026.
//

import Foundation
import SwiftData

@Model
final class Item {
    var timestamp: Date
    
    init(timestamp: Date) {
        self.timestamp = timestamp
    }
}
