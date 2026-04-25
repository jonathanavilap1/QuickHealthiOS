//
//  QuickHealthApp.swift
//  QuickHealth
//
//  Created by Jonathan Avila on 19/04/26.
//

import SwiftUI

@main
struct QuickHealthApp: App {
    @StateObject private var environment = AppEnvironment()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(environment)
        }
    }
}
