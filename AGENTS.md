# MyMoney — Project Architecture & Rules

This file provides full context when continuing development of **MyMoney** on another computer or cloud workspace.

## 1. Target & Hard Constraints
- **Target Device & OS:** iPhone 17, iOS 27.0+, Swift 6 (`SWIFT_STRICT_CONCURRENCY: complete`), SwiftUI, SwiftData, Swift Charts, `App Intents`, Apple `FoundationModels` (`@Generable`).
- **Build & Distribution:** No local Mac required. Project is generated deterministically via **XcodeGen (`project.yml`)** on GitHub Actions (`runs-on: xcode-27`), producing `MyMoney-unsigned.ipa` for **Sidelight** (Free Apple ID).
- **Single App ID Only:** `com.example.mymoney` (configurable in `project.yml`).
- **FORBIDDEN Targets & Entitlements:** Do NOT add Widget Extensions, Notification Service Extensions, App Groups, iCloud/CloudKit Entitlements (`cloudKitDatabase: .none` always), or Push Notifications. Keep all `App Intents` in the main app target.
- **Public Repository Privacy Rule:** STRICTLY NO hardcoded personal names, real bank/card brand names, account/phone numbers, emails, or real SMS samples anywhere in code, tests, docs, or git history. Use anonymized dummy placeholders only (e.g., `"테스트카드"`, `"샘플상점"`).
- **Out of Scope:** NO receipt OCR/image input, NO item-level tracking (`TransactionItem`), NO Notion sync.

## 2. Visual System
- Dark-mode first OLED black (`#000000`) with monochrome elevated cards (`#141416`, `Color.white.opacity(0.08)` border).
- Custom deep lavender accent (`AppTheme.toggleLavender`: `Color(red: 0.56, green: 0.51, blue: 0.91)`, `#8E82E8`) for `Toggle` controls, `DatePicker`, active chart highlights, Dutch Pay adjusted price, and calendar today/selected borders.
- Payment account `Picker` in `TransactionEditorSheet` uses `.tint(.white)`.

## 3. Codebase Structure
- `project.yml` — XcodeGen specification (`MyMoney` app target + `MyMoneyTests` unit-test target).
- `.github/workflows/build-ipa.yml` — Runs `xcodegen generate`, iOS Simulator unit tests (`xcodebuild test`), unsigned archive (`xcodebuild archive`), packages `Payload/MyMoney.app` -> `MyMoney-unsigned.ipa`, uploads artifact, and publishes GitHub Release on `v*` tags.
- `Sources/Models/` — SwiftData models (`Account`, `Category`, `Transaction` with Dutch Pay `originalAmount`/`splitCount`, `MerchantCategoryCache`, `ShortcutDebugLog`, `Budget`, `Goal`, `RecurringRule`, `Enums`, `AppModelContainer`, `DefaultDataSeeder`).
- `Sources/Services/`
  - `NotificationNoiseFilter.swift` — Stage 1 deterministic local Swift regex noise filter.
  - `TossNotificationFastPathParser.swift` — Deterministic pipe-delimited fast-path (Pattern A & B, strict `원\s*결제` / `원\s*취소` disambiguation, cashback amount extraction for separate `+income` entry).
  - `FoundationModelParser.swift` — Stage 2 Apple `FoundationModels` `@Generable` parser + lightweight category classifier.
  - `DeduplicationEngine.swift` — Cross-source (`applePay` <-> `notification`, <= 120s, exact amount & matching type) merge + `unmerge()`. Never auto-merges same-source entries.
  - `TransactionPipelineService.swift` — Coordinates Track A & Track B, `MerchantCategoryCache` learning, cashback income split, and `ShortcutLogStore` (max 50 logs).
  - `TransactionAggregator.swift` & `InsightsAnalytics.swift` — 100% deterministic local Swift aggregations (all subtract `.refund` from net expense).
  - `DutchPayCalculator.swift` — Half-up integer rounding + 3-decimal formatting (`3,333.333원`).
  - `BackupCodec.swift` — Schema `v3` JSON backup/restore with full `v1`/`v2` backward compatibility.
- `Sources/Intents/` — `RecordApplePayIntent` (Track A) and `AutoParseNotificationIntent` (Track B), both `supportedModes = .background`.
- `Sources/Views/` — 3-tab floating dock (`홈`, `인사이트`, `더보기`) + global `+`, Home daily list under Weekly Chart + `전체 보기 >` Calendar flow, 4 dashboard cards, 5 Insights views (`Sources/Views/Insights/`), Category custom `ColorPicker` + `LearnedMerchantsView`, Budgets/Goals/Recurring/Accounts/AllTransactions/DebugLogs, and `TransactionEditorSheet` (collapsible category picker on edit + Dutch Pay UI).
- `Tests/` — `MyMoneyTests.swift` and `ColorHexTests.swift` (26 unit tests total).

## 4. Release Workflow
1. Update `MARKETING_VERSION` in `project.yml`.
2. Commit and push to `main`, then push a new SemVer tag (e.g., `git tag v1.1.6 && git push origin v1.1.6`).
3. GitHub Actions automatically runs all Simulator unit tests and publishes `MyMoney-unsigned.ipa` to GitHub Releases for Sidelight.
