import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class PhotoTransferTray: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = PhotoTransferTray()

    struct Photo: Identifiable {
        let id: URL
        let thumbnail: NSImage
    }

    @Published private(set) var photos: [Photo] = []
    @Published private(set) var status = ""
    private var panel: NSPanel?
    private var receiveTask: Task<Void, Never>?

    func show() {
        if let panel {
            panel.orderFrontRegardless()
            return
        }
        guard let screen = NSScreen.main else { return }
        let frame = screen.visibleFrame
        let size = CGSize(width: 300, height: 305)
        let panel = NSPanel(
            contentRect: NSRect(x: frame.maxX - size.width - 10, y: frame.midY - size.height / 2,
                                width: size.width, height: size.height),
            styleMask: [.titled, .closable, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        panel.title = "Photo Transfer"
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.level = .floating
        panel.delegate = self
        panel.contentView = NSHostingView(rootView: PhotoTransferTrayView(tray: self))
        self.panel = panel
        panel.orderFrontRegardless()
        startReceiving()
    }

    func windowWillClose(_ notification: Notification) {
        receiveTask?.cancel()
        receiveTask = nil
        panel = nil
    }

    func startReceiving() {
        receiveTask?.cancel()
        guard let directory = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else {
            status = "Downloads folder unavailable."
            return
        }
        status = "Looking for new photos in Downloads…"
        receiveTask = Task {
            let deadline = ContinuousClock.now + .seconds(300)
            do {
                let baseline = try await Task.detached { try Self.imageFiles(in: directory) }.value
                try Task.checkCancellation()
                var seen = Set(baseline.keys)
                var previous: [URL: FileStamp] = [:]
                status = "On your iPhone, select photos and choose Share → AirDrop. Save to Downloads if prompted."
                while ContinuousClock.now < deadline {
                    try await Task.sleep(for: .seconds(1))
                    let files = try await Task.detached { try Self.imageFiles(in: directory) }.value
                    try Task.checkCancellation()
                    for (url, stamp) in files where !seen.contains(url) && previous[url] == stamp {
                        guard let thumbnail = Self.thumbnail(for: url) else { continue }
                        seen.insert(url)
                        photos.removeAll { $0.id == url }
                        photos.insert(Photo(id: url, thumbnail: thumbnail), at: 0)
                        if photos.count > 24 { photos.removeLast() }
                        status = "Drag a photo into another app."
                    }
                    previous = files
                }
                status = "Receiving paused. Select Receive Photos to start again."
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                status = "Couldn’t read Downloads. Check Atoll’s access in Privacy & Security."
            }
        }
    }

    private struct FileStamp: Equatable, Sendable {
        let size: Int
        let modified: Date?
    }

    private nonisolated static func imageFiles(in directory: URL) throws -> [URL: FileStamp] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey,
                                         .fileSizeKey, .contentModificationDateKey]
        let urls = try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles
        )
        let photoExtensions: Set<String> = ["heic", "heif", "jpg", "jpeg", "png", "dng", "tif", "tiff", "gif", "webp", "avif", "bmp"]
        var images: [URL: FileStamp] = [:]
        for url in urls {
            guard let values = try? url.resourceValues(forKeys: keys),
                  values.isRegularFile == true, values.isSymbolicLink != true,
                  photoExtensions.contains(url.pathExtension.lowercased())
                      || UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true,
                  let size = values.fileSize, size > 0 else { continue }
            images[url] = FileStamp(size: size, modified: values.contentModificationDate)
        }
        return images
    }

    private static func thumbnail(for url: URL) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetStatus(source) == .statusComplete,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 200
              ] as CFDictionary) else { return nil }
        return NSImage(cgImage: image, size: .zero)
    }
}

private struct PhotoTransferTrayView: View {
    @ObservedObject var tray: PhotoTransferTray

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tray.status)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3)) {
                    ForEach(tray.photos) { photo in
                        Image(nsImage: photo.thumbnail)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 78, height: 78)
                            .clipShape(.rect(cornerRadius: 9))
                            .accessibilityLabel(photo.id.lastPathComponent)
                            .help(photo.id.lastPathComponent)
                            .onDrag { NSItemProvider(object: photo.id as NSURL) }
                    }
                }
            }
            Button("Receive Photos") { tray.startReceiving() }
        }
        .padding(14)
        .frame(width: 300, height: 305)
        .background(.regularMaterial)
    }
}
