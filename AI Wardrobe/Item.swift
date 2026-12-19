//
//  Item.swift
//  AI Wardrobe
//
//  Created by Dimitar Spasovski on 19/12/2026.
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
