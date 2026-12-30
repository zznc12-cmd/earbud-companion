import SwiftUI
import UserNotifications

@main
struct SubwayGuideApp: App {
    @StateObject private var model = GuideModel()
    var body: some Scene { WindowGroup { ContentView().environmentObject(model) } }
}

struct ContentView: View {
    @EnvironmentObject var model: GuideModel
    @State private var origin = "광운대"
    @State private var destination = "녹번"
    @State private var start = Calendar.current.date(from: DateComponents(hour: 7)) ?? Date()
    @State private var end = Calendar.current.date(from: DateComponents(hour: 9)) ?? Date()
    @State private var showingEditor = false
    @State private var showingSettings = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("더 편안한\n출퇴근을 위해").font(.system(size: 30, weight: .bold)).padding(.top, 10)
                    if let trip = model.journey {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("내 경로").font(.caption.bold()).foregroundColor(.secondary)
                            Text("\(trip.origin) → \(trip.destination)").font(.title2.bold())
                            Text("매일 \(time(trip.startMinute))–\(time(trip.endMinute))").foregroundColor(.secondary)
                            ForEach(Array(trip.legs.enumerated()), id: \.offset) { index, leg in
                                VStack(alignment: .leading, spacing: 5) {
                                    Text("\(leg.line)  \(leg.stations.first ?? "") → \(leg.stations.last ?? "")").font(.headline)
                                    Text(leg.stations.joined(separator: "  ·  ")).font(.caption).foregroundColor(.secondary)
                                    if index < trip.legs.count - 1 { Text("\(leg.stations.last ?? "")역 환승 안내").font(.caption.bold()).foregroundColor(.indigo) }
                                    else { Text("\(trip.destination)역 하차 안내").font(.caption.bold()).foregroundColor(.indigo) }
                                }.padding(.top, 6)
                            }
                            Button("경로 변경") { showingEditor = true }.padding(.top, 4)
                        }.card()
                        VStack(alignment: .leading, spacing: 10) {
                            Text(model.isSimulating ? "가상 주행 중" : "운행 상태").font(.headline)
                            Text(model.status).font(.subheadline)
                            Text(model.gpsStatus).font(.caption).foregroundColor(.secondary)
                            Text("열차 번호는 탑승 확정이 아닌 후보입니다.").font(.caption2).foregroundColor(.secondary)
                        }.card()
                        Button(model.isSimulating ? "가상 주행 중지" : "가상 주행 테스트") {
                            if model.isSimulating { model.stopSimulation() } else { model.simulate() }
                        }.buttonStyle(.borderedProminent).tint(.indigo)
                    } else {
                        Text("출발역과 도착역을 입력하면 환승역과 내릴 역을 안내합니다.").foregroundColor(.secondary)
                        Button("경로 설정하기") { showingEditor = true }.buttonStyle(.borderedProminent).tint(.indigo)
                    }
                    if !model.error.isEmpty { Text(model.error).font(.footnote).foregroundColor(.red) }
                }.padding(22)
            }.background(Color(uiColor: .systemGroupedBackground))
                .navigationTitle("지하철 도우미").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button { showingSettings = true } label: { Image(systemName: "gearshape") } } }
                .sheet(isPresented: $showingEditor) {
                    NavigationStack {
                        Form {
                            Section("출발과 도착") {
                                StationPicker(title: "출발역", selection: $origin, stations: model.catalog.searchable)
                                StationPicker(title: "도착역", selection: $destination, stations: model.catalog.searchable)
                            }
                            Section("매일 감시 시간") {
                                DatePicker("시작", selection: $start, displayedComponents: .hourAndMinute)
                                DatePicker("종료", selection: $end, displayedComponents: .hourAndMinute)
                            }
                            Section { Text("경로는 최소 환승과 역 수를 기준으로 계산합니다. 일부 노선 정보가 최신 운행과 다를 수 있으므로 확인해 주세요.").font(.footnote) }
                        }.navigationTitle("경로 설정").toolbar {
                            ToolbarItem(placement: .cancellationAction) { Button("취소") { showingEditor = false } }
                            ToolbarItem(placement: .confirmationAction) { Button("저장") { if model.save(origin: origin, destination: destination, start: start, end: end) { showingEditor = false } } }
                        }
                    }
                }
                .sheet(isPresented: $showingSettings) { SettingsView().environmentObject(model) }
        }
    }
    private func time(_ minute: Int) -> String { String(format: "%02d:%02d", minute / 60, minute % 60) }
}

struct StationPicker: View {
    let title: String
    @Binding var selection: String
    let stations: [String]
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationLink {
            List(stations.filter { query.isEmpty || $0.localizedStandardContains(query) }, id: \.self) { station in
                Button(station + "역") { selection = station; dismiss() }
            }.searchable(text: $query, prompt: "역 검색").navigationTitle(title)
        } label: { HStack { Text(title); Spacer(); Text(selection + "역").foregroundColor(.secondary) } }
    }
}

struct SettingsView: View {
    @EnvironmentObject var model: GuideModel
    @Environment(\.dismiss) var dismiss
    @State private var key = ""
    var body: some View {
        NavigationStack {
            Form {
                Section("서울시 실시간 열차") {
                    SecureField("인증키 입력", text: $key).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("인증키 저장") { model.saveKey(key); key = "" }
                    Toggle("HTTP 연결 허용", isOn: Binding(get: { model.allowHTTP }, set: { model.setHTTP($0) }))
                    Text("현재 확인된 서울시 API 주소는 암호화되지 않은 HTTP입니다. 이 옵션을 켜면 인증키가 네트워크에 노출될 수 있습니다. 기본값은 꺼짐입니다.").font(.footnote).foregroundColor(.secondary)
                    Text("오늘 이 기기에서 조회한 횟수: \(model.apiCalls)회").font(.caption)
                }
                Section("안내") {
                    Text("아이폰 설정에서 위치 항상 허용과 알림을 켜 주세요. Siri 알림 읽기는 호환 AirPods와 아이폰 설정이 필요합니다.")
                    Text("iOS의 백그라운드 제한과 지하 GPS·통신 상태에 따라 알림이 지연되거나 누락될 수 있습니다.")
                }.font(.footnote)
            }.navigationTitle("설정").toolbar { Button("완료") { dismiss() } }
        }
    }
}

private extension View {
    func card() -> some View { self.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(Color(uiColor: .secondarySystemGroupedBackground)).cornerRadius(18) }
}
