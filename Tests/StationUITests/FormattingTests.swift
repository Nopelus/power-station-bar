import Foundation
import StationUI
import Testing

@Suite struct FormattingTests {
    let english = Localization.english, russian = Localization.russian

    @Test func power() {
        #expect(english.watts(1240.4) == "1,240 W")
        #expect(russian.watts(1240.4) == "1\u{a0}240 Вт")
        #expect(english.watts(-0.3) == "0 W")
    }

    @Test func energy() {
        #expect(english.energy(551.2) == "551 Wh")
        #expect(english.energy(999.6) == "1.0 kWh")
        #expect(russian.energy(1240) == "1,2 кВт·ч")
    }

    @Test func percent() {
        #expect(english.percent(8.6) == "9%")
        #expect(russian.percent(63) == "63%")
    }

    @Test func duration() {
        #expect(english.duration(minutes: 85) == "1h 25m")
        #expect(russian.duration(minutes: 85) == "1 ч 25 мин")
        #expect(russian.duration(minutes: 120) == "2 ч")
        #expect(russian.duration(minutes: 42, spelledOut: true) == "42 минуты")
    }

    @Test(arguments: [nil, 0, -5, 6000, 143_999])
    func meaninglessDurations(minutes: Int?) {
        #expect(english.duration(minutes: minutes) == nil)
    }

    @Test func time() throws {
        let date = try #require(Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 14, hour: 17, minute: 5)))
        #expect(russian.time(date) == "17:05")
        #expect(english.time(date) == "5:05\u{202f}PM")
    }

    @Test func oldTimesComeWithTheirDay() throws {
        let date = try #require(Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 14, hour: 17, minute: 5)))
        #expect(russian.moment(date, now: date + 3600) == "17:05")
        #expect(russian.moment(date, now: date + 24 * 3600) == "14 янв., 17:05")
        #expect(english.moment(date, now: date + 24 * 3600).hasPrefix("Jan 14"))
    }
}
