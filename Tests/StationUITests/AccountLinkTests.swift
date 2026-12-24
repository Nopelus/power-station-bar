import Foundation
import StationUI
import Testing

@Suite struct AccountLinkTests {
    @Test func readsTheAccount() throws {
        let url = try #require(URL(string: "powerstationbar://ecoflow/user?id=1234567890"))
        let link = try #require(AccountLink(url))
        #expect(link.driverID == "ecoflow")
        #expect(link.accountID == "1234567890")
    }

    @Test(arguments: [
        "powerstationbar://ecoflow/user?id=12345",
        "powerstationbar://ecoflow/user?id=123456789012345678901",
        "powerstationbar://ecoflow/user?id=12345a7",
        "powerstationbar://ecoflow/user?id=%D9%A1%D9%A2%D9%A3%D9%A4%D9%A5%D9%A6",
        "powerstationbar://ecoflow/user?id=1234567&id=7654321",
        "powerstationbar://ecoflow/user?id=",
        "powerstationbar://ecoflow/user",
        "powerstationbar://ecoflow/other?id=1234567",
        "powerstationbar:///user?id=1234567",
        "https://ecoflow/user?id=1234567",
    ])
    func rejects(address: String) throws {
        #expect(AccountLink(try #require(URL(string: address))) == nil)
    }
}
