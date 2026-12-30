import Foundation
import CoreLocation
import Security

enum KeyStore {
    private static let service = "app.earbud.subwayguide.seoul"
    static func save(_ value: String) -> Bool {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: "key"]
        SecItemDelete(query as CFDictionary)
        guard !value.isEmpty else { return true }
        var item = query
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
    static func load() -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: "key", kSecReturnData as String: true]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

struct Train: Decodable {
    let trainNo: String
    let statnNm: String
    let updnLine: String
    let statnTnm: String
    let trainSttus: String
    let recptnDt: String
    var id: String { trainNo + "|" + updnLine }
    var timestamp: Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Seoul")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.date(from: recptnDt)
    }
}
struct TrainResponse: Decodable { let realtimePositionList: [Train]? }

enum TrainAPI {
    static func fetch(line: String, key: String) async throws -> [Train] {
        guard (1...9).contains(where: { line == "\($0)호선" }),
              !key.isEmpty, key.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) }),
              let encodedLine = line.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "http://swopenapi.seoul.go.kr/api/subway/\(key)/json/realtimePosition/0/999/\(encodedLine)") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        request.httpShouldHandleCookies = false
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              data.count < 2_000_000 else { throw URLError(.badServerResponse) }
        let decoded = try JSONDecoder().decode(TrainResponse.self, from: data)
        guard let trains = decoded.realtimePositionList else { throw URLError(.cannotParseResponse) }
        return trains.filter { !$0.trainNo.isEmpty && $0.timestamp != nil }
    }
}

/// A candidate is a hypothesis, not proof that the passenger boarded this train.
final class TripTracker {
    let route: [Leg]
    let catalog: RailCatalog
    private(set) var legIndex = 0
    private var lastFix: CLLocation?
    private var movementUntil = Date.distantPast
    private var candidates: [String: (train: Train, first: Date, progress: Int)] = [:]
    private var notified = Set<String>()
    private var transferredAt: Date?
    private var contradictions = 0
    init(route: [Leg], catalog: RailCatalog) { self.route = route; self.catalog = catalog }
    var leg: Leg { route[legIndex] }

    @discardableResult
    func recordFix(_ fix: CLLocation?, now: Date = Date()) -> CLLocation? {
        let validFix = fix.flatMap { (-5...45).contains(now.timeIntervalSince($0.timestamp)) && $0.horizontalAccuracy >= 0 && $0.horizontalAccuracy <= 150 ? $0 : nil }
        if let p = lastFix, let current = validFix, current.timestamp > p.timestamp {
            let elapsed = current.timestamp.timeIntervalSince(p.timestamp)
            let distance = current.distance(from: p)
            if elapsed >= 3 && elapsed <= 120 && distance >= 40 {
                let speed = current.speed >= 0 ? current.speed : distance / elapsed
                if (3...45).contains(speed) { movementUntil = now.addingTimeInterval(90) }
            }
        }
        if let fix = validFix, lastFix == nil || fix.timestamp > lastFix!.timestamp {
            let positions = candidates.values.compactMap { catalog.location($0.train.statnNm, line: leg.line) }
            if !positions.isEmpty && positions.allSatisfy({ $0.distance(from: fix) > 2200 }) {
                contradictions += 1
                if contradictions >= 2 { candidates.removeAll(); transferredAt = nil; contradictions = 0 }
            } else { contradictions = 0 }
            lastFix = fix
        }
        return validFix
    }
    func observe(fix: CLLocation?, trains: [Train], now: Date = Date()) -> (String, [String]) {
        let validFix = recordFix(fix, now: now)
        let moving = now <= movementUntil
        candidates = candidates.filter { now.timeIntervalSince($0.value.train.timestamp ?? .distantPast) <= 180 }
        let fresh = trains.filter { train in
            guard let stamp = train.timestamp else { return false }
            guard (-10...120).contains(now.timeIntervalSince(stamp)),
                  let index = leg.stations.firstIndex(of: stationName(train.statnNm)) else { return false }
            if let toTerminus = catalog.steps(line: leg.line, from: train.statnNm, to: train.statnTnm),
               let endToTerminus = catalog.steps(line: leg.line, from: leg.stations.last ?? "", to: train.statnTnm) {
                return toTerminus == leg.stations.count - 1 - index + endToTerminus
            }
            return true
        }
        for t in fresh {
            guard let i = leg.stations.firstIndex(of: stationName(t.statnNm)) else { continue }
            let isClose = validFix.flatMap { point in catalog.location(t.statnNm, line: leg.line).map { $0.distance(from: point) <= 1000 } } ?? false
            let transferCandidate = transferredAt.map { now.timeIntervalSince($0) <= 1200 && i <= 2 } ?? false
            if let old = candidates[t.id] {
                if i >= old.progress, (t.timestamp ?? .distantPast) > (old.train.timestamp ?? .distantPast) {
                    candidates[t.id] = (t, old.first, i)
                }
            } else if (moving && isClose) || transferCandidate {
                candidates[t.id] = (t, now, i)
            }
        }
        guard !candidates.isEmpty else { return (transferredAt == nil ? "위치와 열차를 비교하는 중" : "환승 열차를 확인하는 중", []) }
        let ordered = candidates.values.filter { now.timeIntervalSince($0.train.timestamp ?? .distantPast) <= 120 }
            .sorted { $0.progress > $1.progress }
        guard let first = ordered.first else { return ("열차 확인 중", []) }
        let index = first.progress
        let label = "\(leg.line) 후보 \(ordered.count)대 · \(first.train.trainNo)열차 \(first.train.statnNm)역 · \(first.train.recptnDt)"
        var alerts: [String] = []
        let endpoint = leg.stations.last ?? ""
        if index >= leg.stations.count - 2 {
            let token = "\(legIndex)-approach"
            if !notified.contains(token) {
                notified.insert(token)
                let message = legIndex < route.count - 1 ? "후보 열차가 \(endpoint)역에 가까워집니다. 환승역을 확인하세요." : "후보 열차가 \(endpoint)역에 가까워집니다. 내릴 역을 확인하세요."
                alerts.append(message)
            }
        }
        if index == leg.stations.count - 1 && ["0", "1", "2"].contains(first.train.trainSttus) {
            let token = "\(legIndex)-arrival"
            if !notified.contains(token) { notified.insert(token); alerts.append("후보 열차가 \(endpoint)역 부근입니다. 현재 역을 확인하세요.") }
            if legIndex < route.count - 1 {
                legIndex += 1; candidates.removeAll(); lastFix = nil; transferredAt = now
            }
        }
        return (label, alerts)
    }
}
