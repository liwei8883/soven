//
//  SovenBackgroundSettings.swift
//  Soven
//
//  Two settings pages Android has and the shell was missing:
//  "Background & notifications" (what the phone lets the agent do while the
//  app is away, with the way to the system switches) and "Hands" (what Hands
//  are, and why the switch is not on iPhone). Android: ui/settings/
//  BackgroundScreen.kt and HandsScreen.kt.
//

import SwiftUI
import UIKit
import UserNotifications

// MARK: - Background & notifications

struct SovenBackgroundView: View {
    @State private var notifications: UNAuthorizationStatus = .notDetermined
    @State private var refresh: UIBackgroundRefreshStatus = .available
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        SovenPage(title: AppLocalized("Background & notifications")) {
            notificationsCard
            // What the phone really posts (SovenScheduler, SovenHub.notify): a routine's
            // reminder, and a note another device sent; a routine never runs in the background.
            SovenCaption(text: AppLocalized("A notification is how the agent gets your attention: a routine came due and waits for you to open the app, or another of your devices sent a note through the hub."))
            backgroundCard
            SovenCaption(text: AppLocalized("iOS pauses apps that are not on screen. With Background App Refresh on, iOS can wake the app for a moment around a routine's due time to post the reminder; the routine itself still waits for you to open the app."))
            devicesCard
            SovenCaption(text: AppLocalized("Long tasks are better placed on a computer that stays on. Your computers run them in full and send the result here."))
        }
        .task { await read() }
        .nmOnChange(of: scenePhase) { phase in
            // Back from the system Settings: the switches may have moved.
            if phase == .active { Task { @MainActor in await read() } }
        }
    }

    // MARK: Notifications

    private var notificationsCard: some View {
        SovenCard {
            switch notifications {
            case .authorized, .provisional, .ephemeral:
                SovenRowLabel(title: AppLocalized("Notifications"), value: AppLocalized("Allowed"), chevron: false)
            case .notDetermined:
                SovenActionRow(title: AppLocalized("Notifications"), value: AppLocalized("Not asked yet")) {
                    requestNotifications()
                }
            case .denied:
                SovenActionRow(title: AppLocalized("Notifications"), value: AppLocalized("Off")) {
                    openSystemSettings()
                }
            @unknown default:
                SovenRowLabel(title: AppLocalized("Notifications"), value: "…", chevron: false)
            }
            if notifications == .denied {
                SovenRowDivider()
                SovenActionRow(title: AppLocalized("Open Settings"), titleColor: SovenTones.action, chevron: false) {
                    openSystemSettings()
                }
            }
        }
    }

    // MARK: Background refresh

    private var backgroundCard: some View {
        SovenCard {
            switch refresh {
            case .available:
                SovenRowLabel(title: AppLocalized("Background App Refresh"), value: AppLocalized("On"), chevron: false)
            case .denied:
                SovenActionRow(title: AppLocalized("Background App Refresh"), value: AppLocalized("Off")) {
                    openSystemSettings()
                }
            case .restricted:
                SovenRowLabel(title: AppLocalized("Background App Refresh"), value: AppLocalized("Restricted"), chevron: false)
            @unknown default:
                SovenRowLabel(title: AppLocalized("Background App Refresh"), value: "…", chevron: false)
            }
            if refresh == .denied {
                SovenRowDivider()
                SovenActionRow(title: AppLocalized("Open Settings"), titleColor: SovenTones.action, chevron: false) {
                    openSystemSettings()
                }
            }
        }
    }

    private var devicesCard: some View {
        SovenCard {
            SovenLinkRow(title: AppLocalized("Computers")) { SovenComputersView() }
        }
    }

    // MARK: State

    @MainActor
    private func read() async {
        refresh = UIApplication.shared.backgroundRefreshStatus
        notifications = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    private func requestNotifications() {
        Task { @MainActor in
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            await read()
        }
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }
}

// MARK: - Hands

struct SovenHandsView: View {
    var body: some View {
        SovenPage(title: AppLocalized("Hands")) {
            SovenCard {
                paragraph(AppLocalized("Hands are the agent's way of operating a device itself: tapping through apps, filling forms, reading what is on screen. On Android and on your computers the agent can take the controls when you let it."))
            }
            SovenCard {
                SovenRowLabel(title: AppLocalized("On this iPhone"), value: AppLocalized("Not on iPhone"), chevron: false)
                SovenRowDivider()
                paragraph(AppLocalized("iOS does not let one app operate another, so there is no switch here: the agent can only act inside Soven. It can open pages in the in-app browser, keep its files and run its routines; other apps on this phone are out of its reach by design."))
                SovenRowDivider()
                paragraph(AppLocalized("Your other devices can hand this iPhone a task while Soven is open here: start a message there with @ and this iPhone's name."))
            }
            SovenCard {
                SovenLinkRow(title: AppLocalized("Hands on your computers")) { SovenComputersView() }
            }
            SovenCaption(text: AppLocalized("A computer with Soven Desktop can operate its own apps, terminal and browser. Ask from here and the result comes back to this chat."))
        }
    }

    private func paragraph(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
    }
}
