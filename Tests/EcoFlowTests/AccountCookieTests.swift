import EcoFlow
import Testing

@Suite struct AccountCookieTests {
    private let value = "%7B%22token%22%3A%22t%22%2C%22user%22%3A%7B%22userId%22%3A%221234567890123456789%22%7D%7D"

    @Test(arguments: [".ecoflow.com", "ecoflow.com", "account.ecoflow.com"])
    func readsTheAccount(domain: String) {
        #expect(AccountCookie.accountID(name: "userInfo", domain: domain, value: value) == "1234567890123456789")
    }

    @Test func readsANumber() {
        let value = #"{"user":{"userId":1234567890123456789}}"#
        #expect(AccountCookie.accountID(name: "userInfo", domain: ".ecoflow.com", value: value) == "1234567890123456789")
    }

    @Test(arguments: [("userInfo", "notecoflow.com"), ("userInfo", "ecoflow.com.example.org"), ("other", ".ecoflow.com")])
    func ignoresOtherCookies(name: String, domain: String) {
        #expect(AccountCookie.accountID(name: name, domain: domain, value: value) == nil)
    }

    @Test(arguments: ["", "%", "null", "{}", "%7B%22user%22%3Anull%7D", #"{"user":{"userId":null}}"#])
    func ignoresAnythingElseInside(value: String) {
        #expect(AccountCookie.accountID(name: "userInfo", domain: ".ecoflow.com", value: value) == nil)
    }
}
