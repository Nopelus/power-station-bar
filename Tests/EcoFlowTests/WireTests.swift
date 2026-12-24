import Testing
@testable import EcoFlow

struct WireTests {
    private let now = ContinuousClock.now
    private let bodies: [Bytes] = [[1, 2, 3], [0x5A, 0x5A, 0, 1, 9, 0], Bytes(repeating: 0x5A, count: 300)]
    private var stream: Bytes { bodies.flatMap { OuterFrame.encode(.packet, $0) } }

    @Test func checksums() {
        #expect(crc8("123456789".utf8) == 0xF4)
        #expect(crc16("123456789".utf8) == 0xBB3D)
    }

    // MARK: Packets

    @Test(arguments: [UInt8(2), 3]) func packetsRoundTrip(version: UInt8) {
        for payload in [[], Bytes(0..<200)] {
            let packet = Packet(version: version, to: 0x35, commandSet: 0x35, command: 0x86, payload: payload)
            #expect(Packet(packet.encoded(), unmasking: true) == packet)
            #expect(Packet.encodedLength(header: packet.encoded()[...]) == packet.encoded().count)
        }
    }

    @Test func damagedPacketsAreRejected() {
        let bytes = Packet(version: 3, to: 2, commandSet: 1, command: 1, payload: Bytes(0..<20)).encoded()
        for index in bytes.indices {
            var damaged = bytes
            damaged[index] ^= 0x01
            #expect(Packet(damaged, unmasking: true) == nil)
            #expect(Packet(Bytes(bytes[..<index]), unmasking: true) == nil)
        }
    }

    @Test func endMarkReplacesTheChecksum() {
        var bytes: Bytes = [0xAA, 0x13, 5, 0]
        bytes += [crc8(bytes), 0x0D, 0x5C, 0, 0, 0, 0, 0, 2, 0x21, 1, 1, 0xFE, 0x15]
        bytes += [1 ^ 0x5C, 2 ^ 0x5C, 3 ^ 0x5C, 0xBB ^ 0x5C, 0xBB ^ 0x5C]
        #expect(Packet(bytes, unmasking: true)?.payload == [1, 2, 3])
    }

    @Test func batteryPackPacketIsReadable() throws {
        let packet = try #require(Packet(hex(batteryPackPacket), unmasking: true))
        #expect(packet.route == Route(source: 0x30, commandSet: 0x40, command: 0x30))
        #expect(packet.payload == Bytes("battery pack".utf8))
    }

    // MARK: Frames

    @Test(arguments: [1, 2, 7, 20, 10_000]) func framesSurviveSplittingAndJoining(chunk: Int) {
        var buffer = FrameBuffer()
        var found: [Bytes] = []
        for start in stride(from: 0, to: stream.count, by: chunk) {
            found += buffer.feed(Bytes(stream[start...].prefix(chunk)), at: now, scan: OuterFrame.scan).map(\.body)
        }
        #expect(found == bodies)
    }

    @Test func noiseBetweenFramesIsSkipped() {
        var buffer = FrameBuffer()
        let noise: Bytes = [0, 0x5A, 1, 2, 0x5A, 0x5A, 0, 1, 0xFF, 0xFF, 7]
        #expect(buffer.feed(noise + stream + noise, at: now, scan: OuterFrame.scan).map(\.body) == bodies)
    }

    @Test func corruptedFrameDoesNotAffectTheNext() {
        var buffer = FrameBuffer()
        var damaged = OuterFrame.encode(.packet, [1, 2, 3])
        damaged[7] ^= 0xFF
        #expect(buffer.feed(damaged + stream, at: now, scan: OuterFrame.scan).map(\.body) == bodies)
    }

    @Test func frameThatNeverCompletesIsGivenUp() {
        var buffer = FrameBuffer()
        let falseStart: Bytes = [0x5A, 0x5A, 0x10, 1, 0x00, 0x20]
        #expect(buffer.feed(falseStart + stream, at: now, scan: OuterFrame.scan).isEmpty)
        #expect(buffer.feed([], at: now + .seconds(3), scan: OuterFrame.scan).map(\.body) == bodies)
    }
}
