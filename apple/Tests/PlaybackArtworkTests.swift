import CryptoKit
import ImageIO
import CoreGraphics
import XCTest
@testable import DXProtocol

final class PlaybackArtworkTests: XCTestCase {
    private let first = Data(repeating: 41, count: 413)
    private let second = Data(repeating: 87, count: 413)
    private func hash(_ bytes: Data) -> String {
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    private func temporary() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    func testWatchOnlyAcceptsAnOptedInLiveThumbnailAndDropsOldGrant() throws {
        let key = hash(first)
        let grant: [String: Any] = ["watchUpdates": true, "watchArtwork": true]
        let state: [String: Any] = ["watchRevision": String(repeating: "a", count: 32),
                                    "artworkKey": key, "playbackState": 3, "position": 15]
        var watch = WatchStateRefresh()
        watch.grant(grant)
        var current = state
        watch.observe(&current)
        XCTAssertEqual(current["artworkKey"] as? String, key)
        let revision = try XCTUnwrap(watch.request("wake"))
        var resumed = try XCTUnwrap(watch.refreshed(["watchRevision": revision, "position": 33],
                                                    id: "wake", current: current))
        watch.observe(&resumed)
        XCTAssertEqual(resumed["artworkKey"] as? String, key)
        for invalid in [0, 1, 7] {
            current = state
            current["playbackState"] = invalid
            watch.observe(&current)
            XCTAssertNil(current["artworkKey"])
        }
        current = state
        current["watchRevision"] = "stale"
        watch.observe(&current)
        XCTAssertNil(current["artworkKey"])
        let legacy: [[String: Any]] = [[:], ["watchUpdates": true], ["watchArtwork": true],
                                        ["watchUpdates": true, "watchArtwork": 1],
                                        ["watchUpdates": true, "watchArtwork": "true"]]
        for offer in legacy {
            watch.grant(grant)
            watch.grant(offer)
            current = state
            watch.observe(&current)
            XCTAssertFalse(watch.artworkEnabled)
            XCTAssertNil(current["artworkKey"])
        }
    }

    func testWatchDecoderAcceptsSmallSquareJPEGAndRejectsOtherPayloads() throws {
        func picture(_ width: Int, _ height: Int, type: String = "public.jpeg") throws -> Data {
            let space = CGColorSpaceCreateDeviceRGB()
            let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.setFillColor(red: 0.1, green: 0.7, blue: 0.8, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            let image = try XCTUnwrap(context.makeImage())
            let out = NSMutableData()
            let destination = try XCTUnwrap(CGImageDestinationCreateWithData(out, type as CFString, 1, nil))
            CGImageDestinationAddImage(destination, image, nil)
            XCTAssertTrue(CGImageDestinationFinalize(destination))
            return out as Data
        }
        for size in [28, 40, 56] {
            let bytes = try picture(size, size)
            XCTAssertEqual(PlaybackArtwork.watchThumbnail(bytes)?.width, size)
        }
        XCTAssertNil(PlaybackArtwork.watchThumbnail(nil))
        XCTAssertNil(PlaybackArtwork.watchThumbnail(first))
        XCTAssertNil(PlaybackArtwork.watchThumbnail(try picture(40, 56)))
        XCTAssertNil(PlaybackArtwork.watchThumbnail(try picture(128, 128)))
        XCTAssertNil(PlaybackArtwork.watchThumbnail(try picture(40, 40, type: "public.png")))
        XCTAssertNil(PlaybackArtwork.watchThumbnail(try picture(28, 28) + Data(count: 1701)))
    }

    func testWatchUsesOnlyTheSmallImageForTheCurrentSongAndReopensIt() throws {
        let dir = try temporary()
        let tile = Data(repeating: 23, count: 1700)
        let large = Data(repeating: 23, count: 1701)
        let key = hash(tile)
        let tooBig = hash(large)
        var store = PlaybackArtwork(directory: dir, limit: 64, maxBytes: 1700)
        store.select(tooBig)
        store.receive(tooBig, encoded: large.base64EncodedString())
        XCTAssertNil(store.image)
        store.select(key)
        store.receive(key, encoded: tile.base64EncodedString())
        XCTAssertEqual(store.image, tile)
        store.select(hash(second))
        store.receive(key, encoded: tile.base64EncodedString())
        XCTAssertNil(store.image)
        try large.write(to: dir.appendingPathComponent(tooBig + ".jpg"))
        var restored = PlaybackArtwork(directory: dir, limit: 64, maxBytes: 1700)
        restored.select(tooBig)
        XCTAssertNil(restored.image)
        restored.select(key)
        XCTAssertEqual(restored.image, tile)
        restored.select(nil)
        XCTAssertNil(restored.image)
    }

    func testOfflinePictureRequiresBothTheOriginalApprovedPlayerAndTheOriginalKey() throws {
        let dir = try temporary()
        let player = UUID()
        let scope = try XCTUnwrap(PlaybackArtwork.scope(player))
        let data = Data("cached local picture".utf8)
        let key = hash(data)
        var live = PlaybackArtwork(directory: dir)
        live.select(key, playerScope: scope)
        live.receive(key, encoded: data.base64EncodedString())
        XCTAssertEqual(live.offlineImage(key, approved: player), data)
        XCTAssertNil(live.offlineImage(key, approved: UUID()))
        XCTAssertNil(live.offlineImage(hash(Data()), approved: player))
        var reopened = PlaybackArtwork(directory: dir)
        reopened.restoreOffline(key, scope: nil, approved: player)
        XCTAssertNil(reopened.image)
        reopened.restoreOffline(key, scope: scope, approved: nil)
        XCTAssertNil(reopened.image)
        reopened.restoreOffline(key, scope: scope, approved: UUID())
        XCTAssertNil(reopened.image)
        reopened.restoreOffline(key, scope: scope, approved: player)
        XCTAssertEqual(reopened.offlineImage(key, approved: player), data)
        reopened.select(nil)
        XCTAssertNil(reopened.offlineImage(key, approved: player))
        XCTAssertNil(reopened.playerScope)
    }

    func testResumeFromDiskAndSurviveEviction() throws {
        let dir = try temporary().appendingPathComponent("art")
        let key = hash(first)
        var store = PlaybackArtwork(directory: dir)
        store.select(key)
        XCTAssertTrue(store.needs(key))
        store.receive(key, encoded: first.base64EncodedString())
        XCTAssertFalse(store.needs(key))
        var fresh = PlaybackArtwork(directory: dir)
        fresh.select(key)
        XCTAssertEqual(fresh.image, first)
        try FileManager.default.removeItem(at: dir)
        fresh.select(key)
        XCTAssertEqual(fresh.image, first)
        fresh.select(hash(second))
        XCTAssertNil(fresh.image)
        fresh.receive(hash(second), encoded: second.base64EncodedString())
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.path))
        fresh.select(key)
        XCTAssertTrue(fresh.needs(key))
    }

    func testStaleAndInvalidTransfersAreIgnored() throws {
        let dir = try temporary()
        var store = PlaybackArtwork(directory: dir)
        let key = hash(second)
        store.select(hash(first))
        store.select(key)
        store.receive(hash(first), encoded: first.base64EncodedString())
        store.receive(key, encoded: first.base64EncodedString())
        store.receive(key, encoded: "invalid!!")
        XCTAssertTrue(store.needs(key))
        XCTAssertNil(store.image)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), [])
        store.receive(key, encoded: second.base64EncodedString())
        store.select(nil)
        store.receive(key, encoded: second.base64EncodedString())
        XCTAssertNil(store.image)
        XCTAssertFalse(store.needs(key))
    }

    func testCorruptAndOversizedFilesCanBeRepaired() throws {
        let dir = try temporary()
        let key = hash(first)
        let file = dir.appendingPathComponent(key + ".jpg")
        for bad in [Data(), second, Data(repeating: 8, count: 49153)] {
            try bad.write(to: file)
            var store = PlaybackArtwork(directory: dir)
            store.select(key)
            XCTAssertTrue(store.needs(key))
            store.receive(key, encoded: first.base64EncodedString())
            XCTAssertEqual(try Data(contentsOf: file), first)
        }
    }

    func testDiskFailureLeavesTheVerifiedImageInMemory() throws {
        let path = try temporary().appendingPathComponent("blocked")
        try Data().write(to: path)
        let key = hash(first)
        var store = PlaybackArtwork(directory: path)
        store.select(key)
        store.receive(key, encoded: first.base64EncodedString())
        XCTAssertEqual(try Data(contentsOf: path), Data())
        XCTAssertFalse(store.needs(key))
        XCTAssertEqual(store.image, first)
    }

    func testRejectsInvalidKeysAndPayloadLengths() throws {
        let dir = try temporary()
        var store = PlaybackArtwork(directory: dir)
        for key in [hash(first).uppercased(), String(hash(first).dropFirst()), "../art", "", hash(first) + "\n"] {
            store.select(key)
            XCTAssertFalse(store.needs(key))
        }
        for bad in [Data(), Data(repeating: 4, count: 49153)] {
            store.select(hash(bad))
            store.receive(hash(bad), encoded: bad.base64EncodedString())
            XCTAssertNil(store.image)
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), [])
    }

    func testPruningProtectsTheCurrentKeyAndUnrelatedFiles() throws {
        let dir = try temporary()
        let other = dir.appendingPathComponent("other.jpg")
        try first.write(to: other)
        var store = PlaybackArtwork(directory: dir, limit: 1)
        for item in [first, second] {
            store.select(hash(item))
            store.receive(hash(item), encoded: item.base64EncodedString())
        }
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertEqual(Set(names), Set([hash(second) + ".jpg", "other.jpg"]))
        XCTAssertEqual(store.image, second)
        XCTAssertEqual(try Data(contentsOf: other), first)
    }
}
