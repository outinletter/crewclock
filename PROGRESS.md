# PROGRESS — CrewClock

> 새 세션에서 "PROGRESS.md 읽고 이어서 해줘" 라고 하면 이 파일부터 읽고 작업을 이어갑니다.
> **세션을 마칠 때마다 아래 '현재 상태 / 다음 할 일 / 최근 세션 로그'를 갱신하세요.**

_최초 생성: 2026-11-26 (자동 수집 정보 기반)_

## 프로젝트 개요
- **설명:** CrewClock for iOS  _(출처: README.md)_
- **유형:** 기타(문서/자료)
- **경로:** `/Volumes/Data/Project/CrewClock`
- **먼저 읽을 문서:** `AGENTS.md`, `README.md`

## 현재 상태
- 브랜치 `feature/iflight-tab`(미커밋): iFlight 탭. 로그인 후 이번 달·다음 달 스케줄(`getMySchedule` fromDate/toDate)과 비행별 편조를 자동 수집해 `iflight-cache.json`(Application Support)에 저장, 오프라인 조회·검색.
- 기기에서 Okta Verify 로그인 성공 확인. getMySchedule 400(SYS_005)은 헤더 처리(Json_Only 불리언) 수정으로 해결 예상, 빌드 통과·기기 미확인.

## 다음 할 일
- [ ] (보류) Safari 공유 확장으로 한 달치 스케줄·편조 수집 — 개인 빌드용. 토큰은 포털 `sessionStorage.csrfheader`(= `_token_` 헤더), PC에서 11월 6편 편조 약 1초 확인
- [ ] App Store 빌드에서 iFlight 탭 제외 여부 결정 (심사 위험 5.2.2·2.1·5.1.2)
- [ ] 기기에서 Okta 로그인 → 자동 수집 → 오프라인 조회 확인 (`ios-native/CrewClockNative/IFlightView.swift`)
- [ ] 확인되면 스케줄을 Store의 Flight로 가져오기 연결 (`Store.swift`, `ImportFlow.swift`)

## 주의사항 / 결정된 사항
- Settings는 5번째 탭이다(톱니 시트에서 되돌림). 탭 값: 0 Briefing, 1 Roster, 2 Alarms, 4 Settings(탭). iFlight는 탭이 아니라 Settings 안 항목.
- iFlight 연동은 비공개 내부 API 사용. 연락처는 표시·저장하지 않음. App Store 빌드에 넣기 전 사내 규정·심사 검토 필요.

## 최근 세션 로그

- 2026-12-07 — 브리핑 사진 배경 흐림, 대형 위젯 알람·출발·도착 시간 바(현재 시각 마커), 소형 위젯 순차 알람→출발→도착 표시, 1.0.8(116) 업로드 / 위젯 대형 확대 문제는 폰 재시작 후 재확인 필요
- 2026-12-07 — 편조 행 간격 추가 축소, 휴식 플래너 고급 옵션을 아이콘+요약 카드로 강조·휴식 라벨 한글화, 1.0.8(115) 업로드 / 기기 확인 필요
- 2026-12-07 — 앱 문구 한글화(L()/LF() 헬퍼, ko.lproj), 브리핑 카드 모서리 clip, 소형 위젯을 중형 디자인으로, 1.0.8(114) 업로드 / 대형 위젯 확대 안 되는 문제는 폰 재시작 후 재확인 필요
- 2026-12-07 — iFlight 화면 상단 탭·검색 재배치, 편조 카드 재디자인(한글 이름 병기 시도), 통계 화면 정리·가장 가까운 비행 기준, 브리핑 카드 모서리 14pt, 1.0.8(113) 업로드 / 대형 위젯이 기기에서 중형으로 되돌아가는 문제는 원인 미확인(기기 확인 필요)
- 2026-12-07 — 브리핑 비행 카드에 도착 도시 사진 배경·도시명 표시(앱 번들에 CityImages 추가), 1.0.8(112) 업로드 / 기기 확인 필요
- 2026-12-07 — 중형 위젯을 브리핑 카드 스타일로, 대형(4x4)을 CrewNextAlarm 위젯 패밀리에 통합(공항 54pt), 설정에 언어(한국어 기본/English) 추가(Resources/ko.lproj, 정적 문구만 번역·일부 보간 문구는 영어 유지), 1.0.8(111) 업로드 / 기기 확인 필요
- 2026-12-07 — 편조 행 사번 옆 (FLY/TVL) 괄호 표기, iFlight 카드 배경 중심 사각형 번짐, 검색창 항상 표시로 탭 스위치 위치 고정, 1.0.8(110) TestFlight 업로드 / 기기 확인 필요- 2026-11-28 — iFlight 카드 그라데이션, 다가오는 비행 위·지난 비행 흐리게 아래로 정렬, 기기 설치 / 화면 확인 남음
<!-- 최신이 위로. 형식: YYYY-MM-DD — 한 일 / 남은 일 -->
- 2026-12-07 — 편조 행(이름+우측 사번, 자동 줄바꿈), iFlight 연동 버튼을 Settings 최상단 카드로, 1.0.8(109) TestFlight 업로드 / 기기 확인 필요
- 2026-12-07 — 설정 화면 섹션 재배치(Alarms·Home bases·Flight duty·…·About), 1.0.8(108) TestFlight 업로드 / 기기 확인 필요(Roster·Briefing 정리, iFlight→Settings, 통계 시트)
- 2026-12-07 — UI 중복 정리: Roster 시계 카드 단순화, Briefing 카드 병합(zones 카드·Next alarm 줄 제거), iFlight 탭 제거→Settings 항목+Briefing 편조 카드, 통계는 Roster 툴바 시트, 레스트 고급 설정 접기 / 기기 확인·업로드 안 함
- 2026-12-06 — 레스트 계획에 서비스 간격·크루 그룹(A/B/C) 추가, Live Activity 리마인더 레이아웃(줄어드는 바), 쇼업 섹션 분리, 1.0.8(107) TestFlight 업로드 / 기기 확인 필요(레스트 UI·Live Activity·위젯)
- 2026-12-06 — Settings를 5번째 탭으로 복귀(탭 값 4), 대비·Dynamic Type 개선, 시차 바 눈금 정렬, 지도 베이스 중심, 큰 위젯을 별도 'CrewClock flight card'로 분리, 1.0.8(106) TestFlight 업로드 / 기기에서 위젯 갤러리·화면 확인 필요
- 2026-12-06 — 쇼업 설정명·반복 횟수·Roster 듀얼 클럭·4x4(systemLarge) 위젯(도시 사진 미번들, 그라데이션 대체)·1.0.8(105) TestFlight 업로드 / 도시 사진 58장 번들(Commons, CityImages/CREDITS.txt), iFlight 탭 디자인 통일 / 기기 확인·재업로드 필요
- 2026-12-06 — Roster 탭에 비행 통계(월/연/전체 루트 맵·블록타임·거리·공유 이미지) 추가, airport_coords.json 내장, 프로젝트 재생성 / 기기 확인 필요
- 2026-12-06 — Live Activity·Briefing 비행 카드에 알람 시계열 바(CrewTimelineBar, Shared) 추가 / 기기 확인 필요
- 2026-12-06 — 인터벌 리마인드에 작업 시간(workMinutes) 추가(Stop 후 작업 시간+간격 뒤 재알림), Live Activity 알람 경과 시 다음 알람으로 갱신 타이머 / 기기 확인 필요
- 2026-11-28 — 푸시(2d9a5d7), 심사 점검(iFlight 위험 5건), 공유 확장 방식 토큰 확인 / 공유 확장은 보류
- 2026-11-28 — Sync 바를 This Month/Next Month 두 버튼으로 정리(Home·Reload 제거), 설치 / 기기 확인 남음
- 2026-11-28 — Sync 버튼을 이번 달/다음 달 작은 버튼으로 분리(해당 월만 캐시 교체) / 기기 확인 남음
- 2026-11-28 — 비행 카드+편조 표시, Settings 탭→Briefing 톱니 시트, Sync 바 재디자인, 설치 / 수집 결과 확인 남음
- 2026-11-28 — 로그인 성공, 400 원인(헤더) 수정·Sync 버튼 가독성 개선 / 기기 재확인 남음
- 2026-11-28 — iFlight 자동 수집·오프라인 저장 구현 / 기기 검증 남음
- 2026-11-28 — iFlight 실험 탭 추가·설치 / 기기 검증 남음
- 2026-11-26 — PROGRESS.md 생성
