import XCTest
@testable import SubwayGuide

final class RouteTests: XCTestCase {
    func catalog() -> RailCatalog {
        RailCatalog(stations: [], edges: ["1호선": [["광운대", "석계"], ["석계", "종로3가"]],
                                         "3호선": [["종로3가", "홍제"], ["홍제", "녹번"]]])
    }
    func testTransferAndStationOrder() {
        let legs = catalog().route("광운대역", "녹번역")
        XCTAssertEqual(legs?.map(\.line), ["1호선", "3호선"])
        XCTAssertEqual(legs?.first?.stations, ["광운대", "석계", "종로3가"])
        XCTAssertEqual(legs?.last?.stations, ["종로3가", "홍제", "녹번"])
    }
    func testDirectAndMissingRoutes() {
        XCTAssertEqual(catalog().route("광운대", "석계")?.count, 1)
        XCTAssertNil(catalog().route("광운대", "광운대"))
        XCTAssertNil(catalog().route("광운대", "없는역"))
    }
    func testOvernightSchedule() {
        let trip = Journey(origin: "광운대", destination: "녹번", startMinute: 22 * 60, endMinute: 7 * 60, enabled: true, legs: [])
        let c = Calendar.current
        let late = c.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 23))!
        let morning = c.date(from: DateComponents(year: 2026, month: 1, day: 2, hour: 6))!
        let noon = c.date(from: DateComponents(year: 2026, month: 1, day: 2, hour: 12))!
        XCTAssertTrue(trip.isActive(late)); XCTAssertTrue(trip.isActive(morning)); XCTAssertFalse(trip.isActive(noon))
    }
}
