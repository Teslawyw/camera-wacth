import AppKit
import SwiftUI
import UserNotifications
import CameraWacthCore

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        UNUserNotificationCenter.current().delegate = self
        DispatchQueue.main.async {
            for window in NSApp.windows where window.styleMask.contains(.titled) {
                window.titlebarAppearsTransparent = true
                window.titleVisibility = .hidden
                window.titlebarSeparatorStyle = .none
                window.styleMask.insert(.fullSizeContentView)
                window.isMovableByWindowBackground = true
                window.backgroundColor = NSColor(calibratedRed: 0.032, green: 0.039, blue: 0.035, alpha: 1)
                window.minSize = NSSize(width: 1180, height: 780)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}

@main
@MainActor
struct CameraWacthApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("Camera Wacth", id: "main") {
            RootView()
                .environmentObject(model)
                .frame(minWidth: 1180, minHeight: 780)
                .background(Color.cwCanvas)
        }
        .defaultSize(width: 1440, height: 950)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands {
            CameraWacthCommands(model: model)
        }

        MenuBarExtra {
            MenuBarContent()
                .environmentObject(model)
        } label: {
            Image(systemName: model.isMonitoring ? "record.circle.fill" : "video.fill")
        }
        .menuBarExtraStyle(.menu)
    }
}

struct MenuBarContent: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(model.activeProject?.name ?? "Camera Wacth")
        Text(model.monitorStatusText)
            .foregroundStyle(.secondary)
        Divider()
        Button(model.isMonitoring ? "停止监听" : "开始监听") {
            if model.isMonitoring { model.stopMonitoring() } else { model.startMonitoring() }
        }
        Button("立即采样") {
            model.sampleNow()
        }
        .disabled(!model.isMonitoring)
        Button("生成巡检汇报") {
            model.createManualReport()
        }
        .disabled(model.activeProject == nil)
        Divider()
        Button("显示主窗口") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        Button("打开设置") {
            model.section = .settings
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        Divider()
        Button("退出 Camera Wacth") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q", modifiers: [.command])
    }
}

@MainActor
struct CameraWacthCommands: Commands {
    @ObservedObject var model: AppModel

    var body: some Commands {
        CommandMenu("监听") {
            Button(model.isMonitoring ? "停止监听" : "开始监听") {
                if model.isMonitoring { model.stopMonitoring() } else { model.startMonitoring() }
            }
            .keyboardShortcut("l", modifiers: [.command, .shift])

            Button("立即采样") {
                model.sampleNow()
            }
            .keyboardShortcut("s", modifiers: [.command, .shift])
            .disabled(!model.isMonitoring)

            Divider()

            Button("生成一次巡检汇报") {
                model.createManualReport()
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])

            Button("切换到 QTAKE Monitor") {
                model.setMonitorSource(.qtake)
            }
            Button("切换到模拟机位") {
                model.setMonitorSource(.simulator)
            }
        }
    }
}
