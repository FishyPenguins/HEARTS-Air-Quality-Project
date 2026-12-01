//
//  HEARTS_APP.swift
//
//  Created by Abner Garza on 9/15/26.
//

import SwiftUI

@main
struct HEARTSApp: App {
    init() {
        // Lets HEARTS show notifications even while the app is open
        NotificationManager.shared.setUp()
        // Our own font (Nunito)
        HeartsFont.register()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}
