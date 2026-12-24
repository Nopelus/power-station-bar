import SwiftUI

/// The stations in range. Asks even about a single one, because it could be a neighbor's.
struct StationPicker: View {
    let candidates: [Candidate]
    let choose: (Candidate.ID) -> Void
    @Environment(\.localization) private var text

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if candidates.isEmpty { ProgressView().controlSize(.small) }
                Text(message)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(candidates) { candidate in
                Button { choose(candidate.id) } label: { row(candidate) }
                    .controlSize(.large)
            }
        }
    }

    private var message: String {
        switch candidates.count {
        case 0: text(.chooseNone)
        case 1: text(.chooseConfirm)
        default: text(.chooseCount, candidates.count)
        }
    }

    private func row(_ candidate: Candidate) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(candidate.station.model).lineLimit(1)
            Spacer()
            Text(detail(candidate)).font(.subheadline).foregroundStyle(.secondary).layoutPriority(1)
        }
        .frame(maxWidth: .infinity)
    }

    /// Two stations of one model differ by the end of their serial numbers, which is also on their labels.
    private func detail(_ candidate: Candidate) -> String {
        let twins = candidates.count { $0.station.model == candidate.station.model }
        return twins > 1 ? "\(candidate.brand) …\(candidate.station.id.suffix(4))" : candidate.brand
    }
}
