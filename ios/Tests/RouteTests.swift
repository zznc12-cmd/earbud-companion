import XCTest
import CoreLocation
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
    func testTrainCandidateAndTransferAfterGPSLoss() {
        let stations = [Station(name: "광운대", lat: 37.6, lon: 127, lines: ["1호선"]),
                        Station(name: "석계", lat: 37.598, lon: 127, lines: ["1호선"]),
                        Station(name: "종로3가", lat: 37.596, lon: 127, lines: ["1호선", "3호선"])]
        let rail = RailCatalog(stations: stations, edges: ["1호선": [["광운대", "석계"], ["석계", "종로3가"]], "3호선": [["종로3가", "녹번"]]])
        let tracker = TripTracker(route: rail.route("광운대", "녹번")!, catalog: rail)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Seoul"); formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        func train(_ station: String, _ date: Date) -> Train {
            Train(trainNo: "TEST", statnNm: station, updnLine: "0", statnTnm: "종로3가", trainSttus: "1", recptnDt: formatter.string(from: date))
        }
        func fix(_ lat: Double, _ date: Date) -> CLLocation {
            CLLocation(coordinate: CLLocationCoordinate2D(latitude: lat, longitude: 127), altitude: 0,
                       horizontalAccuracy: 20, verticalAccuracy: 20, course: 0, speed: 8, timestamp: date)
        }
        let first = tracker.observe(fix: fix(37.6, start), trains: [train("광운대", start)], now: start)
        XCTAssertTrue(first.1.isEmpty)
        let second = start.addingTimeInterval(30)
        let approaching = tracker.observe(fix: fix(37.598, second), trains: [train("석계", second)], now: second)
        XCTAssertTrue(approaching.0.contains("후보")); XCTAssertEqual(approaching.1.count, 1)
        let third = start.addingTimeInterval(60)
        let transfer = tracker.observe(fix: nil, trains: [train("종로3가", third)], now: third)
        XCTAssertEqual(transfer.1.count, 1); XCTAssertEqual(tracker.leg.line, "3호선")
    }
}
