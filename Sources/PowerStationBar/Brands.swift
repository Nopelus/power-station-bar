import AnkerSolix
import EcoFlow
import StationKit

/// A brand the app supports. To add one, write its driver and list it here.
struct Brand {
    let driver: any StationDriver
    /// Needed only when the driver asks for a credential.
    var makeSignIn: (@MainActor (@escaping SignInHandler) -> any BrandSignIn)?

    static let all = [
        Brand(driver: EcoFlowDriver(), makeSignIn: { EcoFlowSignIn(handler: $0) }),
        Brand(driver: AnkerSolixDriver()),
    ]
}
