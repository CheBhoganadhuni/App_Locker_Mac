import SwiftUI
import AppKit
import ServiceManagement

struct AppInfo: Identifiable {
    let id = UUID()
    let name: String
    let bundleID: String
    let icon: NSImage
}

struct SettingsView: View {
    @ObservedObject private var lockManager = LockManager.shared
    @State private var apps: [AppInfo] = []
    @State private var searchText = ""
    @State private var isScanning = false

    private var filteredApps: [AppInfo] {
        guard !searchText.isEmpty else { return apps }
        return apps.filter {
            $0.name.localizedCaseInsensitiveContains(searchText) ||
            $0.bundleID.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(filteredApps) { app in
                    AppRow(app: app)
                }

                Section {
                    LoginItemToggle()
                }
            }
            .searchable(text: $searchText, prompt: "Search apps")
            .navigationTitle("Locked Apps (\(lockManager.lockedBundleIDs.count))")
            .toolbar {
                ToolbarItem(placement: .automatic) {
                    Button(action: scanApps) {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .disabled(isScanning)
                }
            }
            .overlay {
                if isScanning {
                    ProgressView("Scanning…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.regularMaterial)
                }
            }
        }
        .onAppear { scanApps() }
    }

    private func scanApps() {
        guard !isScanning else { return }
        isScanning = true

        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            let appDir = URL(fileURLWithPath: "/Applications")
            let urls = (try? fm.contentsOfDirectory(
                at: appDir,
                includingPropertiesForKeys: nil,
                options: .skipsHiddenFiles
            )) ?? []

            var result: [AppInfo] = []
            for url in urls where url.pathExtension == "app" {
                guard
                    let bundle = Bundle(url: url),
                    let bundleID = bundle.bundleIdentifier
                else { continue }

                let name = (bundle.infoDictionary?["CFBundleDisplayName"] as? String)
                    ?? (bundle.infoDictionary?["CFBundleName"] as? String)
                    ?? url.deletingPathExtension().lastPathComponent

                let icon = NSWorkspace.shared.icon(forFile: url.path)
                icon.size = NSSize(width: 32, height: 32)

                result.append(AppInfo(name: name, bundleID: bundleID, icon: icon))
            }

            result.sort {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }

            DispatchQueue.main.async {
                apps = result
                isScanning = false
            }
        }
    }
}

// MARK: - Row

struct AppRow: View {
    let app: AppInfo
    @ObservedObject private var lockManager = LockManager.shared

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: app.icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 2) {
                Text(app.name)
                    .fontWeight(.semibold)
                Text(app.bundleID)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Toggle("", isOn: Binding(
                get: { lockManager.isLocked(app.bundleID) },
                set: { locked in
                    if locked {
                        lockManager.lock(bundleID: app.bundleID)
                    } else {
                        lockManager.unlock(bundleID: app.bundleID)
                    }
                }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Login Item

struct LoginItemToggle: View {
    @State private var isEnabled: Bool = (SMAppService.mainApp.status == .enabled)

    var body: some View {
        Toggle("Launch at Login", isOn: $isEnabled)
            .onChange(of: isEnabled) { _, newValue in
                do {
                    if newValue {
                        try SMAppService.mainApp.register()
                    } else {
                        try SMAppService.mainApp.unregister()
                    }
                } catch {
                    print("[AppLocker] Login item error: \(error.localizedDescription)")
                    // Revert on failure
                    isEnabled = (SMAppService.mainApp.status == .enabled)
                }
            }
    }
}
