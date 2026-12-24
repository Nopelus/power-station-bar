import Foundation
import StationUI
import Testing

@Suite struct LocalizationTests {
    /// The placeholders of every text, by key. A plural text counts with each of its forms.
    private func texts(_ language: String) throws -> [String: [String]] {
        func plist(_ name: String) throws -> [String: Any] {
            let data = try Data(contentsOf: resources.appending(path: "\(language).lproj/\(name)"))
            return try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        }
        var texts = try #require(try plist("Localizable.strings") as? [String: String]).mapValues { [$0] }
        for (key, value) in try plist("Localizable.stringsdict") {
            let rule = try #require((value as? [String: Any])?["stations"] as? [String: String])
            texts[key] = rule.filter { !$0.key.hasPrefix("NSString") }.map(\.value)
        }
        return texts
    }

    private func placeholders(_ text: String) -> [String] {
        text.replacing("%%", with: "").matches(of: /%(\d\$)?(@|ld)/).map { String($0.output.0) }.sorted()
    }

    @Test(arguments: languages)
    func everyPhraseIsTranslated(language: String) throws {
        let texts = try texts(language)
        #expect(Set(texts.keys) == Set(Phrase.allCases.map(\.rawValue)))
        #expect(texts.filter { $0.value.contains("") }.isEmpty)
    }

    @Test func languagesUseTheSamePlaceholders() throws {
        let english = try texts("en"), russian = try texts("ru")
        for (key, forms) in english {
            let all = Set((forms + (russian[key] ?? [])).map(placeholders))
            #expect(all.count == 1, "\(key)")
        }
    }

    @Test(arguments: languages)
    func theBluetoothRequestIsTranslated(language: String) throws {
        let file = resources.appending(path: "\(language).lproj/InfoPlist.strings")
        let texts = try #require(NSDictionary(contentsOf: file) as? [String: String])
        #expect(texts["NSBluetoothAlwaysUsageDescription"]?.isEmpty == false)
    }

    @Test(arguments: [
        (1, "Рядом 1 станция. Выбери свою."), (3, "Рядом 3 станции. Выбери свою."), (5, "Рядом 5 станций. Выбери свою."),
        (11, "Рядом 11 станций. Выбери свою."), (22, "Рядом 22 станции. Выбери свою."),
    ])
    func russianPlurals(count: Int, text: String) {
        #expect(Localization.russian(.chooseCount, count) == text)
    }

    @Test func englishPlurals() {
        #expect(Localization.english(.chooseCount, 1) == "1 station nearby. Choose yours.")
        #expect(Localization.english(.chooseCount, 2) == "2 stations nearby. Choose yours.")
    }

    /// The sign-in pages are separate files, so check that they send people to the same places.
    @Test func signInPagesDifferOnlyInWords() throws {
        func links(_ language: String) throws -> [String] {
            let page = try String(contentsOf: resources.appending(path: "\(language).lproj/ecoflow-sign-in.html"), encoding: .utf8)
            #expect(page.contains("<html lang=\"\(language)\">"))
            return page.matches(of: /href="([^"]+)"/).map { String($0.output.1).replacing(/alert\([^)]*\)/, with: "") }
        }
        let english = try links("en")
        #expect(try links("ru") == english)
        #expect(english.count == 3)
        #expect(english.first?.contains("\(AccountLink.scheme)://ecoflow/user?id=") == true)
    }
}
