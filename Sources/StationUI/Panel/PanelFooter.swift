import SwiftUI

struct PanelFooter: View {
    let state: PanelState
    let perform: (PanelAction) -> Void
    @Environment(\.localization) private var text

    var body: some View {
        HStack {
            switch state.connection {
            case .paused:
                Button(text(.resumeButton)) { perform(.resume) }
            case .choosing where state.canCancelChoosing:
                Button(text(.cancel)) { perform(.cancelChoosing) }.keyboardShortcut(.cancelAction)
            case .connecting, .confirming, .live, .retrying:
                Button(text(.pauseButton)) { perform(.pause) }.help(text(.pauseHelp))
            default:
                EmptyView()
            }
            Spacer()
            menu
        }
    }

    private var menu: some View {
        Menu {
            Picker(text(.showInMenuBar), selection: binding(state.menuBarStyle) { .setMenuBarStyle($0) }) {
                ForEach(MenuBarStyle.allCases, id: \.self) { Text(text($0.phrase)) }
            }
            Toggle(text(.launchAtLogin), isOn: binding(state.launchesAtLogin) { .setLaunchAtLogin($0) })
            Toggle(text(.warnAboutLowBattery), isOn: binding(state.warnsAboutLowBattery) { .setLowBatteryWarning($0) })
            Divider()
            Button(text(.chooseAnotherMenu)) { perform(.chooseAnother) }
            ForEach(state.accountBrands) { brand in
                Button(text(.signInMenu, brand.name)) { perform(.signIn(driverID: brand.id)) }
            }
            Divider()
            Button(text(.copyDiagnostics)) { perform(.copyDiagnostics) }
            Button(text(.about, AppInfo.name)) { perform(.about) }
            Button(text(.quit, AppInfo.name)) { perform(.quit) }
        } label: {
            Image(systemName: "ellipsis.circle").imageScale(.large)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(text(.more))
    }

    private func binding<Value>(_ value: Value, action: @escaping (Value) -> PanelAction) -> Binding<Value> {
        Binding(get: { value }, set: { perform(action($0)) })
    }
}
