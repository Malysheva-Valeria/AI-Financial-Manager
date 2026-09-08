//
//  String+Localized.swift
//  Pet-IOS-Project
//

import Foundation

extension String {
    var localized: String {
        NSLocalizedString(self, comment: "")
    }
}
