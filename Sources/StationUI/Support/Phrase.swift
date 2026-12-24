/// Every text of the app, by its key in Localizable.strings.
/// A test checks that each language has all of them.
public enum Phrase: String, CaseIterable, Sendable {
    // Connection status
    case statusStarting, statusSearching, statusChoosing, statusChecking, statusConnecting, statusConfirming, statusPaused
    case statusNeedsSignIn, statusWrongAccount, statusNoAccess
    case statusBluetoothOff, statusBluetoothDenied, statusBluetoothUnsupported
    case statusCharging, statusDischarging, statusIdle
    case failureCouldNotConnect, failureIncompatible, failureNoResponse, failureConnectionLost
    case failureRefused, failureUnexpectedData, failureNoNewData

    // What to do about it
    case noticeSearching, noticeOthersNearby, noticeConfirming, noticeReadingCredential, noticeCredentialUnavailable
    case noticeSignIn, noticeWrongAccount
    case noticeBluetoothOff, noticeBluetoothDenied, noticeBluetoothUnsupported
    case noticeRetrying, noticeIncompatible
    case chooseConfirm, chooseCount, chooseNone

    // Readings
    case charge, lowBattery, lowBatteryTitle, timeToFull, timeLeft, dataFrom
    case powerIn, powerOut
    case portACIn, portSolarIn, portCarIn, portDCIn, portUSBIn, portACOut, portUSBOut, portDCOut
    case watts, wattHours, kilowattHours, percent, noValue

    // Chart
    case chartMetric, chartPower, chartCharge, chartRange, chartHour, chartDay, chartEmpty, chartTime

    // Buttons and menus
    case pauseButton, pauseHelp, resumeButton, tryAgain, cancel, more
    case signInMenu, openSettings
    case chooseAnotherButton, chooseAnotherMenu
    case showInMenuBar, showBattery, showPercent, showPower
    case launchAtLogin, launchAtLoginFailed, warnAboutLowBattery
    case copyDiagnostics, about, quit
    case untestedModel, reportResults

    // Confirming an account that came from a browser
    case linkTitle, linkMessage, linkConfirm, saveFailed

    // Sign-in window
    case signInTitle, signInMessage, continueWithApple, signInOr
    case signInOtherWays, signInInBrowser, signInWithID
    case email, password, accountID, accountIDMessage, accountIDHint, signIn, save, back
    case regionHint, regionEurope, regionAmerica, pageCrashed
    case signInFailed, signInServerError, signInServerMessage

    // About and the Edit menu
    case aboutNotice, aboutLink
    case closeWindow, editMenu, cut, copy, paste, selectAll
}
