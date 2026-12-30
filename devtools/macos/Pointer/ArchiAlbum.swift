import AppKit
import IOSurface
import ImageIO
import Metal

/// The pictures of Archi beside the pointer, on disk and in memory. They are made once for each build of the app and each kind of screen, in
/// a process of its own (ArchiStudio.swift); until they are there, and if that fails, the live drawing shows. An act is loaded when it is
/// wanted and let go when it was not for some seconds; the everyday ones stay.
@MainActor final class ArchiAlbum {
    /// One strip in memory: shared with the window server and the graphics chip, not copied.
    final class Page {
        let sheet: ArchiSheet, surface: IOSurface; private(set) lazy var texture: MTLTexture? = {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: surface.width, height: surface.height, mipmapped: false); d.usage = .shaderRead
            return device.makeTexture(descriptor: d, iosurface: surface, plane: 0)
        }()
        private let device: MTLDevice
        nonisolated init?(_ folder: URL, _ act: ArchiAct, _ device: MTLDevice) {
            guard let text = try? Data(contentsOf: folder.appendingPathComponent(act.rawValue + ".json")), let sheet = try? JSONDecoder().decode(ArchiSheet.self, from: text), sheet.count == act.count, sheet.columns > 0,
                  let from = CGImageSourceCreateWithURL(folder.appendingPathComponent(act.rawValue + ".png") as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(from, 0, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
            let row = IOSurfaceAlignProperty(kIOSurfaceBytesPerRow, image.width * 4)
            guard let s = IOSurface(properties: [.width: image.width, .height: image.height, .bytesPerElement: 4, .bytesPerRow: row, .pixelFormat: 0x42475241 /* BGRA */]) else { return nil }
            s.lock(options: [], seed: nil); defer { s.unlock(options: [], seed: nil) }
            guard let c = CGContext(data: s.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: s.bytesPerRow, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
            c.setBlendMode(.copy); c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            self.sheet = sheet; surface = s; self.device = device
        }
    }
    private struct Box: @unchecked Sendable { var pages: [ArchiAct: Page]? }

    private let folder: URL, device: MTLDevice
    private var pages: [ArchiAct: Page] = [:], whole: Set<ArchiAct.Group> = [], used: [ArchiAct.Group: CFTimeInterval] = [:], loading: Set<ArchiAct.Group> = [], broken: Set<ArchiAct.Group> = []
    private static var making: [URL: Process] = [:]
    private static let kept: CFTimeInterval = 4

    init(folder: URL, device: MTLDevice) { self.folder = folder; self.device = device }

    func here(_ g: ArchiAct.Group) -> Bool { whole.contains(g) }
    subscript(_ act: ArchiAct) -> Page? { pages[act] }
    /// Bytes of pictures in memory, for measuring.
    var size: Int { pages.values.reduce(0) { $0 + $1.surface.allocationSize } }

    /// Loads what is wanted, off the main thread, and lets go of what was not for a while.
    func want(_ groups: Set<ArchiAct.Group>, _ now: CFTimeInterval) {
        for g in groups.union([.always]) {
            used[g] = now
            guard !here(g), !loading.contains(g), !broken.contains(g) else { continue }
            loading.insert(g); let folder = folder, device = device
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                var all: [ArchiAct: Page]? = [:]
                for a in ArchiAct.allCases where a.group == g { if let p = Page(folder, a, device) { all?[a] = p } else { all = nil; break } }
                let box = Box(pages: all)
                DispatchQueue.main.async { MainActor.assumeIsolated {
                    guard let self else { return }
                    self.loading.remove(g); if let all = box.pages { self.pages.merge(all) { $1 }; self.whole.insert(g) } else { self.broken.insert(g) }
                } }
            }
        }
        for (g, t) in used where g != .always && !groups.contains(g) && now - t > Self.kept { used[g] = nil; whole.remove(g); for a in ArchiAct.allCases where a.group == g { pages[a] = nil } }
    }
    /// Nothing shows for now: all but the everyday ones go at once.
    func rest() { want([], .greatestFiniteMagnitude) }

    // MARK: Made once

    /// The album for a screen, once its pictures are on disk. Has them made if they are not: `ready` is called then, or never; always
    /// later, not before this returns.
    static func open(scale: Int, in root: URL, device: MTLDevice, program: URL? = Bundle.main.executableURL, ready: @escaping @MainActor (ArchiAlbum) -> Void) {
        guard let program, let facts = try? FileManager.default.attributesOfItem(atPath: program.path), let date = facts[.modificationDate] as? Date, let size = facts[.size] as? Int else { return }
        let folder = root.appendingPathComponent("\(Int(date.timeIntervalSince1970))-\(size)-\(scale)x", isDirectory: true), files = FileManager.default
        if files.fileExists(atPath: folder.path) { try? files.setAttributes([.modificationDate: Date()], ofItemAtPath: folder.path); DispatchQueue.main.async { MainActor.assumeIsolated { ready(ArchiAlbum(folder: folder, device: device)) } }; return }
        guard making[folder] == nil else { return }
        let work = root.appendingPathComponent(".making-\(UUID().uuidString)", isDirectory: true), p = Process()
        p.executableURL = program; p.arguments = ["--pointer-pictures", work.path, String(scale)]; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        p.terminationHandler = { p in
            let fine = p.terminationStatus == 0
            DispatchQueue.main.async { MainActor.assumeIsolated {
                let files = FileManager.default; making[folder] = nil
                guard fine, (try? files.moveItem(at: work, to: folder)) != nil || files.fileExists(atPath: folder.path) else { try? files.removeItem(at: work); return }
                tidy(root, but: folder); ready(ArchiAlbum(folder: folder, device: device))
            } }
        }
        try? files.createDirectory(at: root, withIntermediateDirectories: true)
        do { try p.run(); making[folder] = p } catch { try? files.removeItem(at: work) }
    }
    /// Pictures of older builds that nobody opened for three days.
    private static func tidy(_ root: URL, but folder: URL) {
        let files = FileManager.default
        for f in (try? files.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] where f.lastPathComponent != folder.lastPathComponent {
            if let d = try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, d < Date().addingTimeInterval(-3 * 86_400) { try? files.removeItem(at: f) }
        }
    }
}
