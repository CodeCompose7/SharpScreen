import XCTest
@testable import SharpScreen

/// USB accessory link (issue #3): framing, transfer splitting, which tablet
/// USB serves, and what is remembered per tablet.
final class UsbLinkTests: XCTestCase {
    func testFrameRoundTrip() {
        var parser = UsbLink.Parser()
        let payload = Data((0..<300).map { UInt8($0 & 0xFF) })
        let bytes = UsbLink.encode(.data, session: 7, payload: payload)
        XCTAssertEqual(bytes.count, UsbLink.headerSize + 300)
        XCTAssertEqual(Array(bytes.prefix(4)), [3, 7, 0x01, 0x2C])
        XCTAssertEqual(parser.feed(bytes), [UsbLink.Frame(type: .data, session: 7, payload: payload)])
    }

    func testParserHandlesSplitAndBatchedInput() {
        var parser = UsbLink.Parser()
        let a = UsbLink.encode(.open, session: 1)
        let b = UsbLink.encode(.data, session: 1, payload: Data([9, 8, 7]))
        let c = UsbLink.encode(.close, session: 1)
        let stream = a + b + c
        var frames: [UsbLink.Frame] = []
        // One byte at a time: frames come out whole and in order.
        for byte in stream { frames += parser.feed(Data([byte])) }
        XCTAssertEqual(frames.map(\.type), [.open, .data, .close])
        XCTAssertEqual(frames[1].payload, Data([9, 8, 7]))
        // All at once.
        var batched = UsbLink.Parser()
        XCTAssertEqual(batched.feed(stream).count, 3)
    }

    func testParserSkipsUnknownFrameTypes() {
        var parser = UsbLink.Parser()
        let unknown = Data([42, 0, 0, 2, 1, 2])
        let hello = UsbLink.encode(.hello, session: 0, payload: Data([UsbLink.version]))
        XCTAssertEqual(parser.feed(unknown + hello).map(\.type), [.hello])
    }

    /// A pipe opened without a reset can start with the tail of a frame whose
    /// header went to a link that died; syncing skips to the HELLO.
    func testParserSyncedToHelloSkipsTheTailOfAnEarlierFrame() {
        let tail = Data((0..<700).map { UInt8(($0 * 7) & 0xFF) })
        let hello = UsbLink.encode(.hello, session: 0, payload: Data([UsbLink.version]))
        let open = UsbLink.encode(.open, session: 2)
        let stream = tail + hello + open

        var plain = UsbLink.Parser()
        XCTAssertFalse(plain.feed(stream).contains { $0.type == .hello })

        var parser = UsbLink.Parser(syncToHello: true)
        var frames: [UsbLink.Frame] = []
        var i = 0
        while i < stream.count {
            frames += parser.feed(stream.subdata(in: i..<min(i + 3, stream.count)))
            i += 3
        }
        XCTAssertEqual(frames.map(\.type), [.hello, .open])
        XCTAssertEqual(frames[1].session, 2)
    }

    func testTransfersNeverEndOnAWholePacket() {
        XCTAssertEqual(UsbLink.transferSizes(length: 1024, maxPacket: 1024), [1023, 1])
        XCTAssertEqual(UsbLink.transferSizes(length: 16384, maxPacket: 1024), [16383, 1])
        XCTAssertEqual(UsbLink.transferSizes(length: 1500, maxPacket: 1024), [1500])
        XCTAssertEqual(UsbLink.transferSizes(length: 512, maxPacket: 1024), [512])
        XCTAssertEqual(UsbLink.transferSizes(length: 0, maxPacket: 1024), [])
        for length in [1, 4, 511, 512, 1023, 1024, 2048, 65539] {
            let sizes = UsbLink.transferSizes(length: length, maxPacket: 512)
            XCTAssertEqual(sizes.reduce(0, +), length)
            XCTAssertTrue(sizes.allSatisfy { $0 % 512 != 0 }, "\(length): \(sizes)")
        }
    }

    func testActiveTabletIsStickyThenPreferredThenFirst() {
        // The one streaming keeps USB while plugged in.
        XCTAssertEqual(UsbDeviceSelection.active(connected: ["A", "B"], current: "B", preferred: "A"), "B")
        // Otherwise the user's pick, otherwise the first one.
        XCTAssertEqual(UsbDeviceSelection.active(connected: ["A", "B"], current: nil, preferred: "B"), "B")
        XCTAssertEqual(UsbDeviceSelection.active(connected: ["A", "B"], current: "C", preferred: "D"), "A")
        XCTAssertNil(UsbDeviceSelection.active(connected: [], current: "A", preferred: "A"))
    }

    func testStoreRemembersDecisionsNamesAndPreference() {
        let suite = "UsbLinkTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = UsbDeviceStore(defaults: defaults)
        XCTAssertNil(store.decision(for: "R54"))
        store.setDecision(.accessory, for: "R54")
        store.setDecision(.adbOnly, for: "XYZ")
        store.setName("Tab S11 Ultra", for: "R54")
        store.preferred = "R54"
        let reloaded = UsbDeviceStore(defaults: defaults)
        XCTAssertEqual(reloaded.decision(for: "R54"), .accessory)
        XCTAssertEqual(reloaded.decision(for: "XYZ"), .adbOnly)
        XCTAssertEqual(reloaded.name(for: "R54"), "Tab S11 Ultra")
        XCTAssertEqual(reloaded.decidedSerials, ["R54", "XYZ"])
        reloaded.forget("R54")
        XCTAssertNil(reloaded.decision(for: "R54"))
        XCTAssertNil(reloaded.name(for: "R54"))
        XCTAssertNil(reloaded.preferred)
    }

    func testAccessoryProductIDs() {
        XCTAssertTrue(AccessoryLink.isAccessory(vendor: 0x18D1, product: 0x2D00))
        XCTAssertTrue(AccessoryLink.isAccessory(vendor: 0x18D1, product: 0x2D01))
        XCTAssertFalse(AccessoryLink.isAccessory(vendor: 0x18D1, product: 0x4EE7))
        XCTAssertFalse(AccessoryLink.isAccessory(vendor: 0x04E8, product: 0x2D00))
    }

    func testAccessoryClientPorts() {
        XCTAssertFalse(AccessoryClientPorts.contains(65000))
        AccessoryClientPorts.insert(65000)
        XCTAssertTrue(AccessoryClientPorts.contains(65000))
        AccessoryClientPorts.remove(65000)
        XCTAssertFalse(AccessoryClientPorts.contains(65000))
    }

    /// An open link that went away (app closed, cable out) is reopened as is;
    /// a switch or open that never worked stays failed until replug or restart.
    func testLostLinksAreToldApartFromFailedOnes() {
        XCTAssertTrue(AccessoryLink.State.failed("disconnected").isLost)
        XCTAssertTrue(AccessoryLink.State.failed("write failed").isLost)
        XCTAssertFalse(AccessoryLink.State.failed("switch: device gone").isLost)
        XCTAssertFalse(AccessoryLink.State.failed("the tablet did not enter accessory mode").isLost)
        XCTAssertFalse(AccessoryLink.State.ready.isLost)
    }

    /// A link keeps its port while in run(), so a link stopped mid-switch is
    /// done before the next one on that port resets or opens the tablet.
    func testOneLinkPerPortAtATime() {
        let port = 0x7AB0_0000
        XCTAssertTrue(AccessoryLink.claimPort(port, while: { true }))
        defer { AccessoryLink.releasePort(port) }

        // Another port is independent.
        XCTAssertTrue(AccessoryLink.claimPort(port + 1, while: { true }))
        AccessoryLink.releasePort(port + 1)

        // A second claim waits, and gives up once its link is stopped.
        var checks = 0
        XCTAssertFalse(AccessoryLink.claimPort(port, while: { checks += 1; return checks < 3 }))
        XCTAssertEqual(checks, 3)

        // Released: the next claim gets it straight away.
        AccessoryLink.releasePort(port)
        XCTAssertTrue(AccessoryLink.claimPort(port, while: { true }))
    }
}
