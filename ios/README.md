# 지하철 도우미 iOS 미리보기

SwiftUI iPhone 앱. 이 앱은 다른 앱의 알림을 읽지 않는다. 기존 Android 앱의 로컬 역·노선 데이터를 복사했으며 출처와 라이선스는 Resources에 포함했다. 노선도는 오래된 자료를 포함하므로 최신 정보와 대조해야 한다.

## 빌드

GitHub Actions의 `iOS preview build`는 표준 macOS 실행기에서 XcodeGen으로 프로젝트를 생성하고 미서명 IPA만 빌드한다. 자동 테스트나 일반 브랜치 푸시로는 실행하지 않는다. 실제 빌드가 필요할 때 `ios-v*` 태그를 푸시하거나 기본 브랜치에 워크플로가 있으면 수동 실행한다. 빌드 산출물은 Actions 실행 상세 화면의 `SubwayGuide-unsigned`에서 받을 수 있다. 미서명 IPA는 바로 실행되지 않으며 AltStore Classic에서 사용자 Apple ID로 다시 서명해 설치해야 한다. 공개 저장소의 표준 GitHub 호스팅 실행기는 무료지만 Actions 사용 정책과 저장소 설정에 따른 제한이 적용된다. 서명 갱신은 GitHub Actions를 실행하지 않는다.

`ios-v`로 시작하고 앱 버전과 일치하는 태그를 푸시하면 미서명 IPA, 아이콘, AltStore 소스 JSON을 GitHub Release에 게시한다. AltStore Classic에서 `https://github.com/zznc12-cmd/earbud-companion/releases/latest/download/altstore.json`을 소스로 추가하면 최신 공개 릴리스를 확인할 수 있다. 서명 갱신과 새 버전 업데이트는 별개이며 둘 다 기기와 AltServer 상황에 따라 실패할 수 있다. 초기에 소스 추가와 설치가 실제로 작동하는지 검증이 필요하다.

## 현재 제약

- 초기 미리보기이며 실제 iPhone, AirPods, 지하철 및 AltStore 설치·갱신을 아직 검증하지 않았다. 출퇴근에서 이 앱만 믿고 하차하지 말 것.
- GPS 기반의 저전력 감지는 iOS 상황에 따라 시작이 지연될 수 있고, 지하에서 네트워크나 백그라운드 실행이 중단되면 알림이 누락될 수 있다. 위치를 받아 진행 중인 시간에만 조회가 가능하며 주기적 실행은 보장되지 않는다.
- 열차는 GPS와 가까운 후보를 추정한다. 탑승을 증명하거나 방향·정차역이 모두 일치한다고 보장하지 않으며, 위치 이탈·분기·복수 후보·환승 탐지 보강이 필요하다.
- 서울시 열차 데이터 조회는 사용자가 인증키를 Keychain에 넣고 HTTP 노출 위험을 이해해 직접 활성화한 경우에만 사용한다. 키는 저장소와 빌드에 포함하지 않는다. 조회 한도는 기기별 제한이고 같은 키의 전체 사용량은 아니다.
- 시험 주행은 가상 GPS와 열차 정보를 추정 엔진에 전달하며 실제 GPS와 API를 사용하지 않는다. 실사용 조건의 불확실성과 iOS 백그라운드 실행을 대신 검증하지는 못한다.
- 자동 시간대는 현재 매일 적용된다. 요일 선택, Live Activity, 다수 경로 및 추가적인 실제 상황 시험은 후속 작업이다.

## 서명 갱신

AltStore Classic을 설치한 iPhone과 AltServer가 켜진 PC를 같은 Wi-Fi 또는 USB로 연결한다. AltStore는 만료 전에 갱신을 시도하지만 iOS가 백그라운드 실행을 보장하지 않으므로 AltStore의 남은 일수를 확인한다. 이 작업은 GitHub 빌드 분량과 무관하다.
