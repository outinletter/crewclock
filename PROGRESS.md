# PROGRESS — CrewClock

> 새 세션에서 "PROGRESS.md 읽고 이어서 해줘" 라고 하면 이 파일부터 읽고 작업을 이어갑니다.
> **세션을 마칠 때마다 아래 '현재 상태 / 다음 할 일 / 최근 세션 로그'를 갱신하세요.**

_최초 생성: 2026-11-26 (자동 수집 정보 기반)_

## 프로젝트 개요
- **설명:** CrewClock for iOS  _(출처: README.md)_
- **유형:** 기타(문서/자료)
- **경로:** `/Volumes/Data/Project/CrewClock`
- **먼저 읽을 문서:** `AGENTS.md`, `README.md`
- **앱 규칙 원본:** `/Volumes/Data/Project/_backup/app-claude-md/CrewClock.md` (평소 읽지 않음, 앱 고유 제약이 필요할 때만)

## 현재 상태
- 브랜치 `feature/iflight-tab`. **1.0.12(151) App Store Connect 업로드 완료(2026-12-17), 심사 제출 완료(심사 대기 중, 영상 없음).** 1.0.11(150) 제출은 사용자가 취소. 1.0.10 배포 중.
- 150에는 통계 공유 버튼 수정, 브리핑 출두 행, 출두 후 탑승 시작 표시 포함. 아이폰에는 같은 코드의 개발 빌드 설치, 화면 확인 전.
- 심사 첨부 영상은 1.0.8 것. 스토어(en-US만) 스크린샷은 한국어 화면 → 영어 6장 제작(`app-store/screenshots-1.0.11-en/`), 미업로드.

## 다음 할 일

- [ ] 안드로이드 실기기 확인: 홈 화면 위젯 3종, 진행 알림, 알람 울림·스누즈, iFlight 로그인·수집, 통계 공유, PDF 가져오기 (`android/`)
- [ ] 스토어 앱 이름 `CrewClocks` → `CrewClock` 변경(App Store Connect, 다음 버전 제출 때 함께; 코드·표시 이름은 이미 CrewClock)
- [ ] 1.0.11 심사 결과 확인 (거절되면 메모 저장 → 회신 → 재제출)
- [ ] 다음 버전 제출 때 영어 스크린샷 6장으로 교체(1.0.11 심사는 그대로, 사용자 결정) (`app-store/screenshots-1.0.11-en/`)
- [ ] 새 화면의 실기기 녹화 교체 (`app-store/`)
- [ ] (구현 여부 미정) 4레그 시안의 브리핑·로스터 근무 카드, 위젯 `2/4`, 2편 이후 쇼업 표시 제거 (`ios-native/CrewClockNative/Store.swift`)
- [ ] 기기에서 소·중·대 위젯 배열 확인 (`ios-native/CrewClockWidgets/CrewClockWidgets.swift`)
- [ ] 기기에서 Okta 로그인 → 자동 수집 → 브리핑·로스터 반영 확인 (`ios-native/CrewClockNative/IFlightView.swift`)
- [ ] (보류) Safari 공유 확장으로 한 달치 스케줄·편조 수집 — 개인 빌드용

## 주의사항 / 결정된 사항
- 안드로이드: `android/`(Kotlin·Compose, com.addvalue.crewclock)에 iOS 화면·기능을 이식. 빌드: `JAVA_HOME`=~/.gradle/jdks의 JDK 21, `./gradlew assembleDebug`. iOS Resources를 assets로 공유. 차이: Live Activity→진행 알림, 잠금 화면 위젯·워치 없음. ML Kit(기기 내 OCR, SDK 진단 전송 있음)은 Play 데이터 보안·개인정보 처리방침에 반영 필요.
- iOS 제한: Live Activity는 시작 후 8시간이면 시스템이 끝낸다(잠금 화면에는 최대 4시간 더). 장거리는 앱을 다시 열어야 도착+1시간까지 이어진다.
- 카드·위젯에 항공사 이름·로고를 표시하지 않는다(5.2 상표).
- 편조 펼침은 애니메이션 없이(withoutRowAnimation), 탭은 onTapGesture로 둔다. List 행 높이 애니메이션은 카드가 튀고, Button은 흐려지며 깜빡인다.
- iFlight 포털 일정은 2024-09부터 조회된다. 자정을 넘는 편은 출발·도착 항목이 나뉘어 오며 legId가 같다.
- 테스트·정적 분석은 사용자가 요청할 때만 돌리고, 돌리지 않았으면 건너뛰었다고 보고한다.
- 수정 중 추가 파일이 필요하면 먼저 묻는다. 수정 후에는 바뀐 파일, 정확한 변경, 테스트 절차를 보고한다.
- `CrewClockWatch/`는 아직 앱 타깃에 연결하지 않았다. 워치 앱은 이 Mac의 Xcode가 27.3 기기를 지원하지 않아 TestFlight로만 확인할 수 있다.
- Settings는 5번째 탭이다(톱니 시트에서 되돌림). 탭 값: 0 Briefing, 1 Roster, 2 Alarms, 4 Settings(탭). iFlight는 탭이 아니라 Settings 안 항목.
- iFlight 연동은 비공개 내부 API 사용. 연락처는 표시·저장하지 않음. App Store 빌드에 넣기 전 사내 규정·심사 검토 필요.

## 최근 세션 로그
- 2026-12-17 — 1.0.12(151) 아카이브·ASC 업로드(영상 없이 심사 제출 예정, 한국어 현지화+한국어 스크린샷 8장) → 스크린샷(en 8·ko 9) 교체 후 재제출 완료(영상 없음) / 영어 이름 'CrewClock: Crew Roster Alarm', 한국어 이름 CrewClock 반영해 재제출(13:37)
- 2026-12-17 — Dynamic Island 컴팩트 시각이 잘리지 않게 축소·여백 조정(위젯 확장), 한국어 스토어 스크린샷 8장 제작(app-store/screenshots-ko-1.0.12, 미커밋) / 남음: 기기에서 아일랜드 확인
- 2026-12-17 — 호텔 탭 시 MKLocalSearch로 핀을 찾아 지도 중앙에 표시(폭 약 20km, 실패 시 검색 URL), 안드로이드는 공항 좌표 기준 geo URI / 남음: 기기에서 중앙 표시 확인
- 2026-12-17 — iFlight 12월 동기화로 호텔 수집 확인(Andaz Delhi), 체류 줄을 StayRow로 통일(아이콘 정렬·Dynamic Type·한국어 괄호 공백) iOS 설치 / 남음: 기기 확인
- 2026-12-17 — iFlight 날짜 판정을 '출발지 현지 날짜'로 수정(KE914 12/13 밤, 서울 날짜 규칙은 33쌍 중 15쌍 오류), 동기화 시 같은 편의 날짜 다른 옛 기록 삭제(iOS·안드로이드) / 남음: 기기 설치 후 iFlight 12월 다시 받기(호텔 수집), 기기 확인
- 2026-12-17 — 브리핑에 체류·호텔 카드(AppStore.stayContext), 호텔 이름을 누르면 지도 열기(HotelLine, 로스터 포함), 안드로이드 동일, 개발 빌드 아이폰 설치 / '이전 지상 시간'→'지상 대기 · … (편명 도착 후)' 문구 변경(미설치) / 남음: 기기 확인
- 2026-12-17 — 6시간 미만 지상 대기는 체류(침대·호텔)에서 제외(AppStore.minLayoverMinutes), 로스터 카드 도착 +N 표시, 안드로이드 동일 반영, 개발 빌드 아이폰 설치 / 남음: KE914 날짜 원본(iFlight) 대조, 기기 확인
- 2026-12-13 — 안드로이드에 남은 화면·기능 이식(로스터·알람·설정·가져오기·iFlight·통계·위젯), 빌드·에뮬레이터 확인·푸시 / 남음: 실기기 확인
- 2026-12-13 — 안드로이드 `android/` 기본 화면·알람·파서, 빌드·에뮬레이터 확인 / 남은 기능 이식
- 2026-12-13 — 브리핑에서 지난 비행 선택, 현재 비행 판정을 activeFlight 하나로 통일, 본거지 체류 표시 제거, 위젯·Live Activity UTC 설정 반영, 빌드·푸시 / 남음: 설치(요청 시)·기기 확인, 미업로드
