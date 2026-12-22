import SwiftUI
import AppKit

@main
struct PhotoRecApp: App {
    @NSApplicationDelegateAdaptor(PhotoRecAppDelegate.self) private var appDelegate
    @State private var recovery = RecoveryModel()
    @State private var testdisk = TestDiskModel()
    @State private var screen: AppScreen = .scan

    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("GhostDisk", id: "main") {
            ContentView(screen: $screen)
                .environment(recovery)
                .environment(testdisk)
                .frame(minWidth: PhotoRecDesign.windowMinWidth, minHeight: PhotoRecDesign.windowMinHeight)
                .task {
                    appDelegate.attach(recovery: recovery, testdisk: testdisk)
                }
                .onOpenURL(perform: openDiskImageURL)
                .onChange(of: screen) { _, newValue in
                    appDelegate.screen = newValue
                }
        }
        .defaultSize(width: 1120, height: 790)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About GhostDisk", action: showAbout)
            }
            CommandGroup(replacing: .newItem) {
                Button("Open Disk Image…", action: openDiskImage)
                    .keyboardShortcut("o", modifiers: .command)
                    .disabled(recovery.isCheckingDestination || recovery.isRecovering || testdisk.isEngineBusy)

                Button("Choose Destination…", action: chooseDestination)
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                    .disabled(screen.usesTestDisk || recovery.isRecovering || recovery.isCheckingDestination)
            }
            CommandMenu("Recovery") {
                Button("Start Recovery", action: startRecovery)
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(screen != .scan || !recovery.canStartRecovery)

                Button("Stop Recovery", action: stopRecovery)
                    .keyboardShortcut(".", modifiers: .command)
                    .disabled(screen != .scan || !recovery.isRecovering)

                Button("Show Recovered Files", action: revealRecoveredFiles)
                    .disabled(recovery.recoveredFolderURL == nil)

                Divider()

                Button("File Formats…", action: showFormats)
                    .disabled(screen != .scan || recovery.isRecovering || recovery.isCheckingDestination)

                Button("Refresh Disks", action: refreshDisks)
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                    .disabled(recovery.isCheckingDestination || recovery.isRecovering || recovery.isRefreshing || testdisk.isEngineBusy)
            }
            CommandMenu("TestDisk") {
                Button("Analyse", action: analyse)
                    .disabled(!screen.usesTestDisk || testdisk.isEngineBusy)
                Button("Quick Search", action: quickSearch)
                    .disabled(!screen.usesTestDisk || testdisk.isEngineBusy)
                Button("Deeper Search", action: deeperSearch)
                    .disabled(!screen.usesTestDisk || testdisk.isEngineBusy)
                Button("Stop Search", action: stopSearch)
                    .disabled(!screen.usesTestDisk || !testdisk.isSearching)
                Divider()
                Button("List Files", action: listFiles)
                    .disabled(screen != .browse || testdisk.selectedPartition == nil || testdisk.isEngineBusy)
                Button("Write Partition Table", action: writeTable)
                    .disabled(!screen.usesTestDisk || !testdisk.canWrite || !testdisk.hasPartitionsToWrite)
            }
            CommandGroup(replacing: .help) {
                Button("GhostDisk Help", action: openHelp)
                Button("TestDisk Help", action: openTestDiskHelp)
                Button("CGSecurity Website", action: openWebsite)
                Divider()
                Button("Third-Party Licenses…", action: showLicenses)
                Divider()
                Button("Full Disk Access Settings", action: openFullDiskAccess)
                Button("Show Log in Finder", action: revealLog)
            }
        }

        Window("Third-Party Licenses", id: "licenses") {
            LicensesView()
        }
        .defaultSize(width: 900, height: 640)
    }

    private func openDiskImageURL(_ url: URL) {
        if screen.usesTestDisk {
            testdisk.addDiskImage(url: url)
        } else {
            recovery.addDiskImage(url: url)
        }
    }

    private func showAbout() {
        recovery.showAbout = true
    }

    private func showLicenses() {
        openWindow(id: "licenses")
    }

    private func openDiskImage() {
        if screen.usesTestDisk {
            testdisk.openDiskImagePanel()
        } else {
            recovery.openDiskImagePanel()
        }
    }

    private func chooseDestination() {
        recovery.chooseDestinationPanel()
    }

    private func startRecovery() {
        recovery.requestStartRecovery()
    }

    private func stopRecovery() {
        recovery.stopRecovery()
    }

    private func revealRecoveredFiles() {
        recovery.revealRecoveredFiles()
    }

    private func showFormats() {
        recovery.showFormats = true
    }

    private func refreshDisks() {
        if screen.usesTestDisk {
            testdisk.refreshDisks()
        } else {
            recovery.refreshDisks()
        }
    }

    private func analyse() {
        testdisk.analyse()
    }

    private func quickSearch() {
        testdisk.startSearch(deep: false)
    }

    private func deeperSearch() {
        testdisk.startSearch(deep: true)
    }

    private func stopSearch() {
        testdisk.stopSearch()
    }

    private func listFiles() {
        testdisk.listFiles()
    }

    private func writeTable() {
        testdisk.requestWriteTable()
    }

    private func openHelp() {
        guard let url = PhotoRecLinks.help else { return }
        NSWorkspace.shared.open(url)
    }

    private func openTestDiskHelp() {
        guard let url = PhotoRecLinks.testdiskHelp else { return }
        NSWorkspace.shared.open(url)
    }

    private func openWebsite() {
        guard let url = PhotoRecLinks.website else { return }
        NSWorkspace.shared.open(url)
    }

    private func openFullDiskAccess() {
        if screen.usesTestDisk {
            testdisk.openFullDiskAccessSettings()
        } else {
            recovery.openFullDiskAccessSettings()
        }
    }

    private func revealLog() {
        if screen.usesTestDisk {
            testdisk.revealLog()
        } else {
            recovery.revealLog()
        }
    }
}
