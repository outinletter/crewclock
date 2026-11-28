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
- [ ] 기기에서 Okta 로그인 → 자동 수집 → 오프라인 조회 확인 (`ios-native/CrewClockNative/IFlightView.swift`)
- [ ] 확인되면 스케줄을 Store의 Flight로 가져오기 연결 (`Store.swift`, `ImportFlow.swift`)

## 주의사항 / 결정된 사항
- Settings는 탭이 아니라 Briefing 오른쪽 위 톱니 버튼의 시트로 연다. 탭 값: 0 Briefing, 1 Roster, 2 Alarms, 3 iFlight.
- iFlight 연동은 비공개 내부 API 사용. 연락처는 표시·저장하지 않음. App Store 빌드에 넣기 전 사내 규정·심사 검토 필요.

## 최근 세션 로그
<!-- 최신이 위로. 형식: YYYY-MM-DD — 한 일 / 남은 일 -->
- 2026-11-28 — Sync 바를 This Month/Next Month 두 버튼으로 정리(Home·Reload 제거), 설치 / 기기 확인 남음
- 2026-11-28 — Sync 버튼을 이번 달/다음 달 작은 버튼으로 분리(해당 월만 캐시 교체) / 기기 확인 남음
- 2026-11-28 — 비행 카드+편조 표시, Settings 탭→Briefing 톱니 시트, Sync 바 재디자인, 설치 / 수집 결과 확인 남음
- 2026-11-28 — 로그인 성공, 400 원인(헤더) 수정·Sync 버튼 가독성 개선 / 기기 재확인 남음
- 2026-11-28 — iFlight 자동 수집·오프라인 저장 구현 / 기기 검증 남음
- 2026-11-28 — iFlight 실험 탭 추가·설치 / 기기 검증 남음
- 2026-11-26 — PROGRESS.md 생성
