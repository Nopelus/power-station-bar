// Ported to Swift from SolixBLE (https://github.com/flip-dots/SolixBLE), MIT License, and changed. See NOTICE.

/// A power station model: how to recognise it and how to read it.
struct Model {
    /// Shown to people, and the key by which a saved station finds its model again.
    let name: String
    let recognition: Recognition
    let stream: Stream
    let telemetry: TelemetryMap

    /// What tells the model in an advertisement. The product type is the more reliable one: some
    /// firmware advertises a serial number instead of a name.
    struct Recognition {
        var productTypes: Set<UInt16> = []
        var names: Set<String> = []
        /// For a model whose exact names are not known.
        var namePattern: NamePattern?

        struct NamePattern {
            let contains: String
            let excludes: String
        }

        func matches(name: String) -> Bool {
            if names.contains(name) { return true }
            guard let namePattern else { return false }
            return name.contains(namePattern.contains) && !name.contains(namePattern.excludes)
        }
    }

    /// How the readings arrive.
    struct Stream {
        /// Messages that carry readings.
        let messages: Set<UInt16>
        /// Asks for the current state. It changes nothing on the station. Without it a station stays
        /// silent until a value changes, and some send nothing at all.
        let request: UInt16?

        static let firstGeneration = Stream(messages: [0x300, 0x402, 0x405, 0x840], request: 0x040)
        static let firstGenerationWithoutRequest = Stream(messages: [0x300, 0x402, 0x405], request: nil)
        static let secondGeneration = Stream(messages: [0x300, 0x421, 0x900], request: 0x100)
    }

    static func matching(productType: UInt16?, name: String?) -> Model? {
        catalogue.first { productType.map($0.recognition.productTypes.contains) ?? false }
            ?? catalogue.first { name.map($0.recognition.matches) ?? false }
    }

    static func named(_ name: String) -> Model? {
        catalogue.first { $0.name == name }
    }
}
