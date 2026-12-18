# PROGRESS — CrewClock

> 새 세션에서 "PROGRESS.md 읽고 이어서 해줘"라고 하면 이 파일부터 읽고 이어갑니다. 세션을 마칠 때 '현재 상태 / 다음 할 일 / 최근 변경'을 갱신합니다.
> 앱 규칙 원본(평소 읽지 않음): `/Volumes/Data/Project/_backup/app-claude-md/CrewClock.md` · 원본 전체 이력: `/Volumes/Data/Project/_backup/progress_20261217/CrewClock_PROGRESS.md`

## 프로젝트 개요
- CrewClock for iOS(+ `android/` Kotlin·Compose, com.addvalue.crewclock) · `/Volumes/Data/Project/CrewClock` · 먼저 읽을 문서 `AGENTS.md`, `README.md` · 브랜치 `feature/iflight-tab`

## 현재 상태 (2026-12-17 기준)
- **1.0.12(151) ASC 업로드·심사 제출 완료(심사 대기, 영상 없음)**. 영어 이름 'CrewClock: Crew Roster Alarm', 한국어 이름 CrewClock, 스크린샷 en 8·ko 9 교체 후 재제출(13:37). 1.0.11(150) 제출은 사용자가 취소, 1.0.10 배포 중. 심사 첨부 영상은 1.0.8 것.
- 최근 변경(아이폰에는 개발 빌드 설치, 기기 확인 전): 체류·호텔 카드(`AppStore.stayContext`)·호텔 탭 시 지도 중앙 표시(MKLocalSearch, 안드로이드는 geo URI), 6시간 미만 지상 대기는 체류 제외(`minLayoverMinutes`), 로스터 도착 +N, iFlight 날짜를 '출발지 현지 날짜'로 판정(서울 기준은 33쌍 중 15쌍 오류), Dynamic Island 컴팩트 시각 잘림 수정.
- 안드로이드: 12-13 iOS 화면·기능 이식(로스터·알람·설정·가져오기·iFlight·통계·위젯), 에뮬레이터 확인·푸시, 실기기 확인 전.

## 다음 할 일
- [ ] 1.0.12 심사 결과 확인(거절 시 메모 저장 → 회신 → 재제출)
- [ ] 기기 확인: iFlight 12월 다시 받기(호텔 Andaz Delhi 수집), 호텔 지도 중앙 표시, 아일랜드 시각, 소·중·대 위젯 배열, Okta 로그인 → 자동 수집 → 브리핑·로스터 반영, KE914 날짜 원본 대조
- [ ] 안드로이드 실기기: 홈 화면 위젯 3종, 진행 알림, 알람·스누즈, iFlight, 통계 공유, PDF 가져오기
- [ ] 스토어 앱 이름 `CrewClocks`→`CrewClock` 변경(ASC, 다음 제출 때), 새 화면 실기기 녹화 교체(`app-store/`)
- [ ] (구현 여부 미정) 4레그 시안의 브리핑·로스터 근무 카드, 위젯 `2/4`, 2편 이후 쇼업 표시 제거 (`ios-native/CrewClockNative/Store.swift`)
- [ ] (보류) Safari 공유 확장으로 한 달치 스케줄·편조 수집 — 개인 빌드용

## 주의사항 / 결정된 사항
- 안드로이드 빌드: `JAVA_HOME`=~/.gradle/jdks의 JDK 21, `./gradlew assembleDebug`, iOS Resources를 assets로 공유. 차이: Live Activity→진행 알림, 잠금 화면 위젯·워치 없음. ML Kit(기기 내 OCR, SDK 진단 전송 있음)은 Play 데이터 보안·처리방침에 반영 필요.
- iOS Live Activity는 시작 후 8시간이면 시스템이 끝냄(잠금 화면 최대 4시간 더) → 장거리는 앱을 다시 열어야 도착+1시간까지 이어짐.
- 카드·위젯에 항공사 이름·로고 표시 금지(5.2 상표). 편조 펼침은 애니메이션 없이(`withoutRowAnimation`), 탭은 `onTapGesture`(List 행 높이 애니메이션·Button은 깜빡임).
- iFlight 포털 일정은 2024-09부터 조회, 자정을 넘는 편은 출발·도착 항목이 나뉘며 legId 동일. iFlight 연동은 비공개 내부 API — 연락처는 표시·저장하지 않으며, App Store 빌드 반영 전 사내 규정·심사 검토 필요.
- 테스트·정적 분석은 사용자 요청 시에만 실행(안 돌렸으면 건너뛰었다고 보고). 추가 파일이 필요하면 먼저 묻고, 수정 후 바뀐 파일·변경·테스트 절차를 보고.
- `CrewClockWatch/`는 앱 타깃 미연결(이 Mac의 Xcode가 27.3 기기를 지원하지 않아 TestFlight로만 확인). Settings는 5번째 탭(탭 값: 0 Briefing, 1 Roster, 2 Alarms, 4 Settings), iFlight는 Settings 안 항목.

## 최근 변경
- 2026-12-19 — Android 1.0.12(versionCode 7)·외부 서명 설정 추가. Play Console CrewClock(앱 ID 4974785580093763476, 비공개 Alpha, 최신 코드 6) 확인 / 남음: 업로드 키(~/.android/crewclock-signing.properties) 확보 후 서명 AAB 업로드·테스터 배포
- 2026-12-17 — 1.0.12(151) 업로드·재제출(영어 이름·스크린샷 교체), 호텔·체류 카드, iFlight 날짜 판정 수정, 아일랜드 시각 수정, 한국어 스토어 스크린샷 8장(`app-store/screenshots-ko-1.0.12`, 미커밋)

## 이전 이력 요약
- 12-13: 안드로이드 `android/` 기본 화면·알람·파서 → 남은 기능 이식, 브리핑에서 지난 비행 선택·현재 비행 판정 통일(`activeFlight`)·UTC 설정 위젯 반영
- 1.0.11(150): 통계 공유 버튼 수정, 브리핑 출두 행·출두 후 탑승 시작 표시(영어 스크린샷 6장 `app-store/screenshots-1.0.11-en` 제작, 미사용)
