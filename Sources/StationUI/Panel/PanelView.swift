import StationKit
import SwiftUI

public struct PanelView: View {
    private let state: PanelState
    private let perform: (PanelAction) -> Void
    @Environment(\.localization) private var text

    public init(state: PanelState, perform: @escaping (PanelAction) -> Void) {
        (self.state, self.perform) = (state, perform)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if state.showsReading, let reading = state.reading {
                ChargeView(state: state)
                HStack(alignment: .top, spacing: 8) {
                    PowerTile(.input, reading: reading, isLive: state.isLive)
                    PowerTile(.output, reading: reading, isLive: state.isLive)
                }
                .fixedSize(horizontal: false, vertical: true)
                HistoryChart(history: state.history, now: state.now)
            }
            if state.connection == .choosing {
                StationPicker(candidates: state.candidates) { perform(.choose(stationID: $0)) }
            }
            if let notice = state.notice(text) {
                NoticeView(notice: notice, perform: perform)
            }
            if state.isLive, state.station?.support == .untested {
                untestedNote
            }
            Divider()
            PanelFooter(state: state, perform: perform)
        }
        .padding(16)
        .frame(width: 320)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.headline)
                .lineLimit(1)
                .help(title)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Text(state.status(text))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .layoutPriority(1)
        }
    }

    private var title: String {
        guard state.connection != .choosing, let station = state.station else { return AppInfo.name }
        return station.model
    }

    private var untestedNote: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(text(.untestedModel)).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Button(text(.reportResults)) { perform(.reportResults) }.buttonStyle(.link)
        }
        .font(.subheadline)
    }
}
