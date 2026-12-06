//
//  Drive_PlayApp.swift
//  Drive Play
//
//  Created by lldkinn9 on 2026/12/06.
//

import SwiftUI

@main
struct Drive_PlayApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    @StateObject private var auth: GoogleAuthService
    @StateObject private var browser: DriveBrowserModel
    @StateObject private var player: PlayerController

    init() {
        let auth = GoogleAuthService()
        let drive = DriveAPIClient(auth: auth)
        _auth = StateObject(wrappedValue: auth)
        _browser = StateObject(wrappedValue: DriveBrowserModel(drive: drive))
        _player = StateObject(wrappedValue: PlayerController(drive: drive))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(auth)
                .environmentObject(browser)
                .environmentObject(player)
                .environmentObject(OrientationManager.shared)
                .preferredColorScheme(.dark)
        }
    }
}
