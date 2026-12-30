# MyMoney (iOS Personal Finance Tracker)

iPhone 17 · iOS 27.x · Swift 6 · SwiftUI · SwiftData · Swift Charts · App Intents · Apple Foundation Models 기반의 미니멀 다크모드 개인 가계부 앱입니다.  
Mac 없이 **XcodeGen (`project.yml`) + GitHub Actions (`xcode-27`)**로 Unsigned `.ipa`를 자동 빌드하고 **Sidelight**로 설치·업데이트할 수 있도록 설계되었습니다.

---

## 주요 기능 (v1.1.5)
- **자동 기록 파이프라인 (App Intents, 백그라운드 실행)**
  - **트랙 A (Apple Pay):** 기본 Apple Pay 계좌 자동 배정, `MerchantCategoryCache` 우선 조회 후 미등록 가맹점만 경량 Apple AI 분류
  - **트랙 B (결제 알림/문자):** 1단계 로컬 Regex 노이즈 필터 → 토스 정규식 패스트패스(패턴 A/B, `원 결제`/`원 취소` 엄격 분리, 동시 캐시백 `+수입` 자동 별도 기록) → 비매칭 시 온디바이스 `Foundation Models` `@Generable` 폴백
  - **교차 중복 제거:** 120초 이내 동일 금액·동일 유형의 `Apple Pay ↔ 알림` 교차 소스만 자동 병합 + 상세 화면에서 **병합 해제** 지원
- **홈 & 캘린더 동선**
  - 월별 순지출(환불 차감)·전월 동기간 비교·경과일(`D/Total일`), 주간 막대 그래프, 주간 지출 바로 아래 **오늘(또는 선택 요일) 거래 내역** + **`전체 보기 >` 캘린더 연결**
  - 4종 대시보드 카드: **예산(페이스 계산)**, **카테고리 도넛 차트**, **구독(이번 달 실결제·추가요금 차액 매칭 & 7일 예정)**, **저축 목표**
- **인사이트 탭 (5개 화면, 100% 로컬 결정론적 집계)**
  - 트렌드(`3M`/`6M`/`1Y` 저축률·수입/지출 차트), 카테고리별, 계좌별(`미지정` 포함), 캘린더, 월 결산(이미지 공유)
- **편집 · 관리 · 백업**
  - 거래 편집 시 **접이식 카테고리 피커** & **더치페이**(`2`/`3`/`4`/직접 입력, `#8E82E8` 라벤더 반올림 금액 + 소수점 3자리 표시)
  - 카테고리 **색상 직접 고르기(`ColorPicker`)**, 확장 아이콘 46종, **`기억한 가맹점`** 관리
  - **JSON 백업/복원 (Schema v3 · v1/v2 완벽 하위 호환)** 및 **단축어 디버그 로그(최근 50건)**

---

## 다른 컴퓨터에서 클라우드 형식으로 작업하기

전체 소스와 자동 빌드 파이프라인이 이 원격 GitHub 저장소에 포함되어 있어, 어떤 컴퓨터에서도 바로 이어서 작업할 수 있습니다.

### 방법 1: 브라우저에서 바로 작업 (설치 불필요 — GitHub Codespaces)
1. GitHub 저장소 상단 **`<> Code`** 버튼 → **`Codespaces`** 탭 → **`Create codespace on main`** 클릭
2. `.devcontainer/devcontainer.json` 환경이 자동 구성되며 브라우저 안에서 바로 코드 수정·커밋·태그 푸시가 가능합니다.

### 방법 2: 다른 PC 로컬에 클론해서 작업 (Antigravity / VS Code 등)
```bash
git clone https://github.com/ehguq220/MyMoney.git
cd MyMoney
```
- 저장소 루트의 `AGENTS.md`에 전체 아키텍처·제약 사항(무료 Apple ID, 단일 App ID, 개인정보 금지 등)이 정리되어 있어, 다른 PC의 AI 에이전트에서 폴더를 열어도 즉시 맥락을 이어받아 작업할 수 있습니다.

---

## Unsigned `.ipa` 빌드 및 릴리스 방법
새 버전을 빌드해 GitHub Release(Sidelight 업데이트용)에 올리려면:
1. `project.yml`의 `MARKETING_VERSION`을 올립니다 (예: `1.1.6`).
2. 커밋 후 새 `v*` 태그를 푸시합니다:
   ```bash
   git add .
   git commit -m "Release v1.1.6"
   git tag v1.1.6
   git push origin main --tags
   ```
3. GitHub **Actions → Build Unsigned IPA**가 자동으로 `xcodegen generate` → iOS 시뮬레이터 유닛 테스트(`xcodebuild test`) → Unsigned 아카이브 → `MyMoney-unsigned.ipa` 릴리스 업로드를 수행합니다.
   *(태그 없이 테스트 빌드만 돌리고 싶다면 GitHub 웹의 Actions 탭에서 `Run workflow`를 수동 실행하세요.)*
