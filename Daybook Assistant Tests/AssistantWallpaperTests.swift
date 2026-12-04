import Foundation
import UIKit
import Testing
@testable import Daybook_Assistant

// Classroom → Background: what's stored, the seasons, the frosted tiles, and
// her photo on disk.
@Suite("Assistant backgrounds")
@MainActor
struct AssistantWallpaperTests {

    @Test("A stored background comes back as itself; anything unknown is Sky")
    func resolvesStoredNames() {
        for wallpaper in AssistantWallpaper.allCases {
            #expect(AssistantWallpaper.resolved(wallpaper.rawValue, photoExists: true) == wallpaper)
        }
        #expect(AssistantWallpaper.resolved("aurora", photoExists: true) == .sky)
        #expect(AssistantWallpaper.resolved(nil, photoExists: true) == .sky)
    }

    @Test("Photo with no photo saved is Sky")
    func photoWithoutFile() {
        #expect(AssistantWallpaper.resolved("photo", photoExists: false) == .sky)
    }

    @Test("Only Sky and Plain leave the tiles unfrosted")
    func quietBackgrounds() {
        #expect(AssistantWallpaper.allCases.filter(\.isQuiet) == [.sky, .plain])
    }

    @Test("Tiles keep their card on Sky or Plain and frost over a picture")
    func tileBases() {
        #expect(TileBase(status: .unmarked, quietBackdrop: true) == .card)
        #expect(TileBase(status: .present, quietBackdrop: true) == .card)
        #expect(TileBase(status: .absent, quietBackdrop: true) == .clear)
        #expect(TileBase(status: .unmarked, quietBackdrop: false) == .frosted)
        #expect(TileBase(status: .absent, quietBackdrop: false) == .thinFrost)
    }

    @Test("Seasons follow the day on screen")
    func seasons() throws {
        func season(_ iso: String) throws -> AssistantWallpaper.Season {
            AssistantWallpaper.season(for: try AssistantTestSupport.day(iso))
        }
        #expect(try season("2026-09-01") == .autumn)
        #expect(try season("2026-11-30") == .autumn)
        #expect(try season("2026-12-01") == .winter)
        #expect(try season("2027-02-28") == .winter)
        #expect(try season("2027-03-01") == .spring)
        #expect(try season("2027-05-31") == .spring)
        #expect(try season("2027-06-01") == .summer)
        #expect(try season("2027-08-31") == .summer)
    }

    @Test("A picked photo is saved small, and Remove deletes it")
    func photoSaveAndRemove() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "WallpaperTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let photo = AssistantWallpaperPhoto(directory: directory)
        #expect(!photo.hasPhoto)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let big = UIGraphicsImageRenderer(size: CGSize(width: 3000, height: 2000), format: format).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 3000, height: 1000))
            UIColor.systemPink.setFill()
            context.fill(CGRect(x: 0, y: 1000, width: 3000, height: 1000))
        }
        try await photo.save(try #require(big.pngData()))

        #expect(photo.hasPhoto)
        let saved = try #require(photo.image)
        let longSide = max(saved.size.width, saved.size.height) * saved.scale
        #expect(longSide <= CGFloat(AssistantWallpaperPhoto.longSide))
        #expect(longSide >= CGFloat(AssistantWallpaperPhoto.longSide) - 1)

        photo.remove()
        #expect(!photo.hasPhoto)
        #expect(photo.image == nil)
    }

    @Test("A first read that finds no photo is tried again, and finds it once it's there")
    func failedReadRetried() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "WallpaperTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let photo = AssistantWallpaperPhoto(directory: directory)
        photo.loadIfNeeded()
        #expect(photo.image == nil)

        // The file becomes readable later (as after the first unlock).
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 30), format: format).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try #require(small.jpegData(compressionQuality: 0.8)).write(to: photo.fileURL)

        photo.loadIfNeeded()
        #expect(photo.image != nil)
    }

    @Test("Data that isn't an image is refused")
    func unreadablePhoto() async {
        await #expect(throws: AssistantWallpaperPhoto.ImportError.self) {
            _ = try await AssistantWallpaperPhoto.prepare(Data("not a photo".utf8))
        }
    }
}

// The photo's kept state, its read ahead of the grid and its let-go.
@Suite("Assistant background photo")
@MainActor
struct AssistantWallpaperPhotoTests {

    private static func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "Wallpaper-\(UUID().uuidString)")
    }

    private static func smallJPEG() throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 30), format: format).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        }
        return try #require(image.jpegData(compressionQuality: 0.8))
    }

    // MARK: - #35: hasPhoto kept, not read from disk on every redraw

    @Test("Whether there's a photo follows Save and Remove, without asking the disk on every read")
    func hasPhotoIsKept() async throws {
        let directory = Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let photo = AssistantWallpaperPhoto(directory: directory)
        #expect(!photo.hasPhoto)

        try await photo.save(try Self.smallJPEG())
        #expect(photo.hasPhoto)

        // Gone behind its back: the kept answer stands until Remove, so the
        // grid's redraws never look at the disk.
        try FileManager.default.removeItem(at: photo.fileURL)
        #expect(photo.hasPhoto)

        photo.remove()
        #expect(!photo.hasPhoto)
    }

    @Test("A photo saved on an earlier launch is found when the app starts")
    func hasPhotoFromEarlierLaunch() throws {
        let directory = Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Self.smallJPEG().write(to: directory.appending(path: "photo.jpg"))

        let photo = AssistantWallpaperPhoto(directory: directory)
        #expect(photo.hasPhoto)
    }

    // MARK: - #33: the photo decoded ahead, and let go when it isn't chosen

    @Test("With Photo chosen the photo is read ahead of the grid; with another background it isn't")
    func preloadOnlyWhenChosen() async throws {
        let directory = Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Self.smallJPEG().write(to: directory.appending(path: "photo.jpg"))
        let photo = AssistantWallpaperPhoto(directory: directory)

        await photo.preload(chosen: AssistantWallpaper.sky.rawValue)
        #expect(photo.image == nil)

        await photo.preload(chosen: AssistantWallpaper.photo.rawValue)
        let image = try #require(photo.image)
        #expect(image.size == CGSize(width: 40, height: 30))
    }

    @Test("The photo is let go once another background is chosen, kept while Photo is, and read again next time")
    func photoLetGoUnlessChosen() async throws {
        let directory = Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let photo = AssistantWallpaperPhoto(directory: directory)
        try await photo.save(try Self.smallJPEG())

        photo.release(unlessChosen: AssistantWallpaper.photo.rawValue)
        #expect(photo.image != nil)

        photo.release(unlessChosen: AssistantWallpaper.sky.rawValue)
        #expect(photo.image == nil)
        #expect(photo.hasPhoto)
        #expect(AssistantWallpaper.resolved(AssistantWallpaper.photo.rawValue, photoExists: photo.hasPhoto) == .photo)

        photo.loadIfNeeded()
        #expect(photo.image != nil)
    }

    // MARK: - #20: the wallpaper preload

    @Test("While the photo is read ahead, the grid's own read waits for it rather than decoding it again")
    func loadWaitsForThePreload() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "Wallpaper-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Self.smallJPEG().write(to: directory.appending(path: "photo.jpg"))
        let photo = AssistantWallpaperPhoto(directory: directory)

        let preload = Task { await photo.preload(chosen: AssistantWallpaper.photo.rawValue) }
        for _ in 0..<1_000 where !photo.isPreloading { await Task.yield() }
        #expect(photo.isPreloading)
        photo.loadIfNeeded()
        #expect(photo.image == nil, "the grid decoded it on the main thread")
        await preload.value
        #expect(photo.image != nil, "the preload's photo is shown")
        #expect(!photo.isPreloading)
    }

    @Test("A let-go while the photo is read ahead leaves no photo held, as when the grid read it first")
    func letGoDuringPreloadStillLoads() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "Wallpaper-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Self.smallJPEG().write(to: directory.appending(path: "photo.jpg"))
        let photo = AssistantWallpaperPhoto(directory: directory)

        let preload = Task { await photo.preload(chosen: AssistantWallpaper.photo.rawValue) }
        for _ in 0..<1_000 where !photo.isPreloading { await Task.yield() }
        photo.loadIfNeeded()
        #expect(photo.isPreloading)
        photo.release(unlessChosen: AssistantWallpaper.sky.rawValue)
        await preload.value
        #expect(photo.image == nil, "Sky is chosen: the preload's photo isn't kept")
        #expect(!photo.isPreloading)
        // The next look reads it again.
        photo.loadIfNeeded()
        #expect(photo.image != nil)
    }
}
