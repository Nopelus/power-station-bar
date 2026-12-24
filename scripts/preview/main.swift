// Renders the interface with sample data: preview <Resources> <output folder> [--readme]. Run by scripts/preview.sh.
import StationKit
import StationUI
import SwiftUI

// MARK: Sample data

/// Quarter past ten on a winter morning, in the time zone of the Mac.
let now = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 14, hour: 10, minute: 20))!

let charging: Reading = {
    var reading = Reading()
    (reading.battery, reading.activity, reading.minutesToFull) = (63, .charging, 42)
    (reading.input, reading.output) = (1240, 135)
    reading.ports = [.acIn: 980, .solarIn: 260, .acOut: 88, .usbOut: 35, .dcOut: 12]
    return reading
}()

let low: Reading = {
    var reading = Reading()
    (reading.battery, reading.activity, reading.minutesToEmpty) = (8.6, .discharging, 85)
    (reading.input, reading.output) = (0, 39)
    reading.ports = [.acIn: 0, .solarIn: 0, .acOut: 30, .usbOut: 9]
    return reading
}()

/// Output breathes around 130 W. Solar comes up halfway, wall power joins later.
let hour = History(points: (0..<60).map { minute in
    let x = Double(minute)
    let solar = minute < 14 ? 0 : 260 * min(1, (x - 14) / 12) + 14 * sin(x / 2)
    let wall = minute < 32 ? 0 : 980 + 8 * sin(x)
    let battery = minute < 32 ? 36 - x / 16 : 34 + (x - 32) * 29 / 27
    let output = 125 + 22 * sin(x / 6) + 10 * sin(x / 1.7)
    return .init(time: now.addingTimeInterval((x - 59) * 60), battery: battery, input: solar + wall, output: output)
})

let hourWithGap = History(points: hour.points.filter { !(20..<27).contains(Int($0.time.timeIntervalSince(now) / 60) + 59) })

let day = History(points: (0..<1430).map { minute in
    let x = Double(minute), isCharging = (900..<1000).contains(minute)
    return .init(
        time: now.addingTimeInterval((x - 1430) * 60), battery: minute < 900 ? 95 - x / 12 : min(90, 20 + (x - 900) * 0.7),
        input: isCharging ? 900 : 0, output: 60)
})

func station(_ model: String = "DELTA 3", id: String = "SAMPLE0001", support: Station.Support = .verified) -> Station {
    Station(driverID: "ecoflow", id: id, model: model, support: support)
}

func panel(_ connection: ConnectionState, _ change: (inout PanelState) -> Void = { _ in }) -> PanelState {
    var state = PanelState()
    (state.connection, state.now, state.updated, state.brand) = (connection, now, now, "EcoFlow")
    change(&state)
    return state
}

func withReading(_ connection: ConnectionState, _ reading: Reading = charging, history: History = hour) -> PanelState {
    panel(connection) { ($0.station, $0.reading, $0.history) = (station(), reading, history) }
}

let candidates = [
    Candidate(peripheralID: "", station: station(), brand: "EcoFlow"),
    Candidate(peripheralID: "", station: station(id: "SAMPLE0002"), brand: "EcoFlow"),
    Candidate(peripheralID: "", station: station("SOLIX C1000", id: "A"), brand: "Anker SOLIX"),
]

let panels: [[PanelState]] = [
    [
        withReading(.live, history: hourWithGap),
        withReading(.live, low, history: History(points: hour.points.suffix(1))),
        withReading(.retrying(.connectionLost)),
        {
            var state = withReading(.live, { var reading = Reading(); reading.input = 0; return reading }(), history: History())
            state.station = station("DELTA Pro Ultra with Smart Home Panel 2", support: .untested)
            return state
        }(),
        withReading(.paused(until: now.addingTimeInterval(600))),
    ],
    [
        panel(.searching),
        panel(.searching) { $0.candidates = Array(candidates.suffix(1)) },
        panel(.choosing) { ($0.candidates, $0.canCancelChoosing) = (candidates, true) },
        panel(.choosing) { $0.candidates = Array(candidates.suffix(1)) },
        panel(.choosing),
    ],
    [
        panel(.needsCredential) { $0.station = station() },
        panel(.readingCredential) { $0.station = station() },
        panel(.credentialUnavailable) { $0.station = station() },
        panel(.wrongAccount) { $0.station = station() },
        panel(.retrying(.incompatible)) { $0.station = station() },
    ],
    [panel(.bluetoothOff), panel(.bluetoothDenied), panel(.bluetoothUnsupported), panel(.retrying(.noResponse)), panel(.confirming) { $0.station = station("SOLIX C1000") }],
]

// MARK: Rendering

@MainActor
func render(_ view: some View, appearance: NSAppearance.Name, to file: String) throws {
    let host = NSHostingView(rootView: view)
    let window = NSWindow(
        contentRect: NSRect(x: -10_000, y: 0, width: 10, height: 10), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: appearance)
    window.backgroundColor = .clear
    window.isOpaque = false
    window.contentView = host
    window.setContentSize(host.fittingSize)
    window.orderBack(nil)
    // Charts draw a moment after they appear, and the glow of a new connection has to pass.
    RunLoop.main.run(until: Date().addingTimeInterval(2))

    // Always 2x, whatever display the Mac has.
    let size = host.bounds.size
    let image = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    image.size = size
    host.cacheDisplay(in: host.bounds, to: image)
    try image.representation(using: .png, properties: [:])!.write(to: output.appending(path: "\(file).png"))
    window.close()
}

struct Card: View {
    let state: PanelState

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        PanelView(state: state) { _ in }
            .background(Color(nsColor: .windowBackgroundColor), in: shape)
            .overlay { shape.strokeBorder(Color(nsColor: .separatorColor)) }
    }
}

struct Sheet: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(panels.indices, id: \.self) { row in
                HStack(alignment: .top, spacing: 16) {
                    ForEach(panels[row].indices, id: \.self) { Card(state: panels[row][$0]) }
                }
            }
        }
        .padding(16)
        .background(Color(nsColor: .underPageBackgroundColor))
    }
}

struct Charts: View {
    var body: some View {
        HStack(alignment: .top, spacing: 32) {
            HistoryChart(history: day, now: now, metric: .charge, span: .day)
            HistoryChart(history: day, now: now, span: .day, pointer: now.addingTimeInterval(-8 * 3600))
            HistoryChart(history: hour, now: now, metric: .charge, pointer: now.addingTimeInterval(-1200))
        }
        .frame(width: 288 * 3 + 64)
        .padding(16)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

/// The menu bar item as AppKit draws it, on a flat bar.
struct BarItem: View {
    let state: PanelState
    @Environment(\.localization) private var text

    var body: some View {
        let content = MenuBarContent(state, text: text)
        HStack(spacing: 5) {
            Image(nsImage: BatteryIcon.image(level: content.level, isCharging: content.isCharging, isLow: content.isLow))
            if !content.title.isEmpty { Text(content.title).font(.system(size: 13)).monospacedDigit() }
        }
        .opacity(content.isDimmed ? 0.4 : 1)
    }
}

struct Bar: View {
    var body: some View {
        HStack(spacing: 20) {
            ForEach([100, 35, 8.6, 1], id: \.self) { level in
                BarItem(state: withReading(.live, { var reading = low; reading.battery = level; return reading }()))
            }
            BarItem(state: withReading(.live))
            BarItem(state: { var state = withReading(.live); state.menuBarStyle = .percent; return state }())
            BarItem(state: { var state = withReading(.live); state.menuBarStyle = .battery; return state }())
            BarItem(state: withReading(.searching))
            BarItem(state: panel(.starting))
            Image(systemName: "battery.50percent").font(.system(size: 15))
            Image(systemName: "wifi").font(.system(size: 13))
        }
        .fixedSize()
        .padding(.horizontal, 12)
        .frame(height: 28)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

struct ReadmeBar: View {
    @Environment(\.localization) private var text

    var body: some View {
        HStack(spacing: 18) {
            BarItem(state: withReading(.live))
            // The rest of the menu bar steps back, so that it is clear what the app adds.
            HStack(spacing: 18) {
                Image(systemName: "wifi").font(.system(size: 14))
                Image(systemName: "switch.2").font(.system(size: 13))
                Text(now.formatted(Date.FormatStyle(locale: text.locale).weekday().month().day().hour().minute())).font(.system(size: 13))
            }
            .opacity(0.3)
        }
        .fixedSize()
        .padding(.horizontal, 16)
        .frame(height: 32)
        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color(nsColor: .separatorColor)) }
    }
}

// MARK: Main

let resources = URL(filePath: CommandLine.arguments[1])
let output = URL(filePath: CommandLine.arguments[2])
NSApplication.shared.setActivationPolicy(.prohibited)

func localization(_ language: String, _ locale: String) -> Localization {
    Localization(
        bundle: Bundle(url: resources.appending(path: "\(language).lproj"))!, locale: Locale(identifier: locale))
}

let english = localization("en", "en_US")
if CommandLine.arguments.contains("--readme") {
    try render(Card(state: withReading(.live)).localized(english), appearance: .aqua, to: "panel-light")
    try render(Card(state: withReading(.live)).localized(english), appearance: .darkAqua, to: "panel-dark")
    try render(ReadmeBar().localized(english), appearance: .aqua, to: "menubar")
} else {
    // Increased contrast is missing here: macOS applies it only from System Settings.
    let appearances: [(String, NSAppearance.Name)] = [("light", .aqua), ("dark", .darkAqua)]
    for (language, text) in [("en", english), ("ru", localization("ru", "ru_RU"))] {
        for (name, appearance) in appearances {
            try render(Sheet().localized(text), appearance: appearance, to: "panel-\(language)-\(name)")
            try render(Charts().localized(text), appearance: appearance, to: "charts-\(language)-\(name)")
            try render(Bar().localized(text), appearance: appearance, to: "menubar-\(language)-\(name)")
        }
    }
}
