import AppKit

@MainActor
final class PhotoRecAppDelegate: NSObject, NSApplicationDelegate {
    private weak var model: RecoveryModel?
    private weak var testdisk: TestDiskModel?
    private var pendingURLs: [URL] = []
    var screen: AppScreen = .scan

    func attach(recovery model: RecoveryModel, testdisk: TestDiskModel) {
        self.model = model
        self.testdisk = testdisk
        flushPendingOpens()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        pendingURLs.append(contentsOf: urls)
        flushPendingOpens()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // A write or image copy cannot be stopped part way, so default to staying open.
        if testdisk?.isWriting == true {
            let alert = NSAlert()
            alert.messageText = "TestDisk is still working"
            alert.informativeText = "Quitting now can leave a disk partly written, or a disk image or copy incomplete."
            alert.alertStyle = .critical
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Quit Anyway")
            return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
        }
        let recovering = model?.isRecovering == true
        let searching = testdisk?.isSearching == true
        guard recovering || searching else {
            return .terminateNow
        }
        let alert = NSAlert()
        alert.messageText = recovering ? "Recovery is still running" : "Search is still running"
        alert.informativeText = recovering
            ? "Quit GhostDisk and stop the current recovery?"
            : "Quit GhostDisk and stop the current TestDisk search?"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            model?.stopRecovery()
            testdisk?.stopSearch()
            return .terminateNow
        }
        return .terminateCancel
    }

    private func flushPendingOpens() {
        guard let model else { return }
        let urls = pendingURLs
        pendingURLs.removeAll()
        for url in urls {
            if screen.usesTestDisk {
                testdisk?.addDiskImage(url: url)
            } else {
                model.addDiskImage(url: url)
            }
        }
    }
}
