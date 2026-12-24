// Ported to Swift from ha-ef-ble (https://github.com/rabits/ha-ef-ble), Apache License 2.0, and changed. See NOTICE.

/// Rebuilds frames from Bluetooth notifications, which may split or join them.
struct FrameBuffer {
    enum Scan<Frame> {
        case frame(Frame, length: Int)
        /// Looks like the start of a frame, but the rest has not arrived.
        case incomplete
        /// Not a frame. Go on after this many bytes.
        case skip(Int)
    }

    /// Longer frames do not exist. A larger length field means that the prefix was a coincidence.
    static let maximumLength = 10_000
    private static let patience = Duration.seconds(2)

    private var buffer: Bytes = []
    private var waitingSince: ContinuousClock.Instant?

    /// - Parameter scan: looks at the bytes from the current position on. Never gets an empty slice.
    mutating func feed<Frame>(
        _ data: Bytes, at now: ContinuousClock.Instant, scan: (ArraySlice<UInt8>) -> Scan<Frame>
    ) -> [Frame] {
        // A frame that never completes was a false prefix: step over it instead of waiting forever.
        if let waitingSince, now - waitingSince > Self.patience { buffer.removeFirst() }
        buffer += data
        waitingSince = nil

        var frames: [Frame] = []
        var position = 0
        scanning: while position < buffer.count {
            switch scan(buffer[position...]) {
            case .frame(let frame, let length):
                frames.append(frame)
                position += length
            case .incomplete:
                waitingSince = now
                break scanning
            case .skip(let count):
                position += count
            }
        }
        buffer.removeFirst(min(position, buffer.count))
        return frames
    }
}
