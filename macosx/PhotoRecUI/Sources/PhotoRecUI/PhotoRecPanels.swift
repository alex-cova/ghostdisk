import AppKit
import UniformTypeIdentifiers

enum PhotoRecPanels {
    static func chooseDiskImage() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.data]
        panel.message = "Choose a disk image to recover."
        panel.prompt = "Open"
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func chooseDestination(message: String? = nil) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        panel.message = message ?? "Choose a folder for recovered files."
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func chooseImageSave() -> URL? {
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "image.dd"
        panel.prompt = "Save"
        panel.message = "Choose where to write the disk or partition image."
        return panel.runModal() == .OK ? panel.url : nil
    }
}
