import Foundation
import SwiftUI
import CoreLocation
import UserNotifications
import AVFoundation

@MainActor
final class GuideModel: NSObject, ObservableObject, CLLocationManagerDelegate, UNUserNotificationCenterDelegate {
    @Published var journey: Journey?
    @Published var status = "경로를 설정해 주세요"
    @Published var gpsStatus = "위치 확인 전"
    @Published var error = ""
    @Published var isSimulating = false
    @Published var allowHTTP = UserDefaults.standard.bool(forKey: "allowHTTP")
    @Published var apiCalls = 0
    let catalog: RailCatalog
    private let manager = CLLocationManager()
    private var tracker: TripTracker?
    private var lastFix: CLLocation?
    private var lastPoll = Date.distantPast
    private var polling = false
    private var timer: Timer?
    private var simulationTask: Task<Void, Never>?
    private let speech = AVSpeechSynthesizer()
    private var trackingWindowActive = false

    override init() {
        do { catalog = try RailCatalog.load() }
        catch { catalog = RailCatalog(stations: [], edges: [:]) }
        if let data = UserDefaults.standard.data(forKey: "journey") {
            journey = try? JSONDecoder().decode(Journey.self, from: data)
        }
        super.init()
        manager.delegate = self
        UNUserNotificationCenter.current().delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = 100
        manager.pausesLocationUpdatesAutomatically = true
        manager.allowsBackgroundLocationUpdates = true
        if let journey { tracker = TripTracker(route: journey.legs, catalog: catalog) }
        if catalog.stations.isEmpty { error = "역 데이터를 불러오지 못했습니다." }
        configureLocation()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }
    func save(origin: String, destination: String, start: Date, end: Date) -> Bool {
        guard let legs = catalog.route(origin, destination), !legs.isEmpty else {
            error = "경로를 찾을 수 없습니다. 지원 역과 출발·도착역을 확인하세요."
            return false
        }
        let c = Calendar.current
        let s = c.component(.hour, from: start) * 60 + c.component(.minute, from: start)
        let e = c.component(.hour, from: end) * 60 + c.component(.minute, from: end)
        let trip = Journey(origin: stationName(origin), destination: stationName(destination), startMinute: s, endMinute: e, enabled: true, legs: legs)
        journey = trip; tracker = TripTracker(route: legs, catalog: catalog)
        if let data = try? JSONEncoder().encode(trip) { UserDefaults.standard.set(data, forKey: "journey") }
        status = "출퇴근 시간에 자동 감지를 시도합니다"
        manager.requestWhenInUseAuthorization()
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        configureLocation()
        return true
    }
    func saveKey(_ key: String) {
        if !KeyStore.save(key.trimmingCharacters(in: .whitespacesAndNewlines)) { error = "인증키 저장에 실패했습니다." }
    }
    func setHTTP(_ enabled: Bool) {
        allowHTTP = enabled; UserDefaults.standard.set(enabled, forKey: "allowHTTP")
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if manager.authorizationStatus == .authorizedWhenInUse && journey != nil { manager.requestAlwaysAuthorization() }
        configureLocation()
    }
    private func configureLocation() {
        let authorized = manager.authorizationStatus == .authorizedAlways || manager.authorizationStatus == .authorizedWhenInUse
        guard authorized, journey != nil else { return }
        if CLLocationManager.significantLocationChangeMonitoringAvailable() { manager.startMonitoringSignificantLocationChanges() }
        tick()
    }
    private func tick() {
        guard !isSimulating, let journey else { return }
        let active = journey.isActive()
        if active && !trackingWindowActive {
            trackingWindowActive = true
            manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
            manager.distanceFilter = 100
            manager.startUpdatingLocation()
            status = "이동 확인 중 · 위치 감시가 iOS에 의해 지연될 수 있습니다"
        } else if !active && trackingWindowActive {
            trackingWindowActive = false; manager.stopUpdatingLocation()
            tracker = TripTracker(route: journey.legs, catalog: catalog)
            lastFix = nil; status = "설정 시간 외 · 저전력 대기"
        }
        if active { pollIfNeeded() }
    }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard !isSimulating, let fix = locations.last, fix.horizontalAccuracy >= 0 else { return }
        let old = lastFix
        lastFix = fix
        let time = fix.timestamp.formatted(date: .omitted, time: .shortened)
        let nearby = catalog.stations.min { a, b in
            CLLocation(latitude: a.lat, longitude: a.lon).distance(from: fix) < CLLocation(latitude: b.lat, longitude: b.lon).distance(from: fix)
        }
        let closest = nearby.flatMap { station -> String? in
            let distance = CLLocation(latitude: station.lat, longitude: station.lon).distance(from: fix)
            return distance <= 1000 ? "\(station.name)역 부근 · " : nil
        } ?? ""
        gpsStatus = "GPS 마지막 \(closest)\(time) · 오차 약 \(Int(fix.horizontalAccuracy))m"
        if journey?.isActive() == true {
            if let old, fix.timestamp.timeIntervalSince(old.timestamp) > 3,
               fix.distance(from: old) > 100, fix.speed >= 3 {
                manager.desiredAccuracy = kCLLocationAccuracyBest; manager.distanceFilter = 30
            } else if fix.speed >= 0 && fix.speed < 1 {
                manager.desiredAccuracy = kCLLocationAccuracyHundredMeters; manager.distanceFilter = 100
            }
            tracker?.recordFix(fix)
        }
        tick()
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { gpsStatus = "위치를 확인할 수 없습니다" }
    private func pollIfNeeded() {
        guard !polling, let tracker, allowHTTP, let key = KeyStore.load(), !key.isEmpty else { return }
        let interval: TimeInterval = 60
        guard Date().timeIntervalSince(lastPoll) >= interval else { return }
        let day = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970
        if UserDefaults.standard.double(forKey: "quotaDay") != day {
            UserDefaults.standard.set(day, forKey: "quotaDay"); UserDefaults.standard.set(0, forKey: "quotaCount")
        }
        let used = UserDefaults.standard.integer(forKey: "quotaCount")
        guard used < 900 else { status = "오늘의 조회 제한에 도달했습니다"; return }
        lastPoll = Date(); polling = true
        UserDefaults.standard.set(used + 1, forKey: "quotaCount"); apiCalls = used + 1
        let line = tracker.leg.line, fix = lastFix
        Task {
            defer { polling = false }
            do {
                let trains = try await TrainAPI.fetch(line: line, key: key)
                guard !isSimulating, self.tracker === tracker, journey?.isActive() == true else { return }
                let (message, alerts) = tracker.observe(fix: fix, trains: trains)
                status = message
                for alert in alerts { notify(alert, test: false) }
            } catch { status = "열차 정보를 불러오지 못했습니다. 연결과 인증키를 확인하세요." }
        }
    }
    private func notify(_ message: String, test: Bool) {
        let content = UNMutableNotificationContent()
        content.title = test ? "테스트 · 지하철 도우미" : "지하철 도우미"
        content.body = message
        content.interruptionLevel = .timeSensitive
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
        if test {
            let utterance = AVSpeechUtterance(string: message)
            utterance.voice = AVSpeechSynthesisVoice(language: "ko-KR")
            speech.speak(utterance)
        }
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }
    func simulate() {
        guard let journey, !journey.legs.isEmpty else { error = "먼저 경로를 저장해 주세요."; return }
        simulationTask?.cancel(); isSimulating = true; manager.stopUpdatingLocation(); trackingWindowActive = false
        simulationTask = Task {
            defer { isSimulating = false; configureLocation() }
            let simulationTracker = TripTracker(route: journey.legs, catalog: catalog)
            let virtualStart = Date()
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(identifier: "Asia/Seoul")
            formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
            var virtualStep = 0
            for (legIndex, leg) in journey.legs.enumerated() {
                for (index, station) in leg.stations.enumerated() {
                    guard !Task.isCancelled else { return }
                    let virtualNow = virtualStart.addingTimeInterval(Double(virtualStep) * 30)
                    let coordinate = catalog.location(station, line: leg.line)?.coordinate
                    let simulatedFix = coordinate.flatMap { point -> CLLocation? in
                        guard index < 3 else { return nil }
                        return CLLocation(coordinate: point, altitude: 0, horizontalAccuracy: 20,
                                          verticalAccuracy: 20, course: 0, speed: 8, timestamp: virtualNow)
                    }
                    let virtualTrain = Train(trainNo: "TEST\(legIndex + 1)", statnNm: station, updnLine: "0",
                                             statnTnm: leg.stations.last ?? station, trainSttus: "1",
                                             recptnDt: formatter.string(from: virtualNow))
                    let (detail, alerts) = simulationTracker.observe(fix: simulatedFix, trains: [virtualTrain], now: virtualNow)
                    status = "테스트 · \(detail)"
                    gpsStatus = index > 2 ? "테스트 · 지하 GPS 끊김" : "테스트 · 가상 위치"
                    for alert in alerts { notify(alert, test: true) }
                    virtualStep += 1
                    let seconds = 60.0 / Double(max(1, journey.legs.first?.stations.count ?? 1))
                    try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                }
            }
            status = "테스트 완료"
        }
    }
    func stopSimulation() { simulationTask?.cancel(); speech.stopSpeaking(at: .immediate) }
}
