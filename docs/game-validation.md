# 게임 검증 절차와 관측 결과

0.6.0의 설치와 사용은 [README](../README.md), 로컬 검증과 남은 게임 검증은 [아래 0.6.0 절](#060-release-verification)을 참고한다. 이전 버전의 게임 관측은 아래에 보존했다.

사용자가 게임에서 생성한 첫 진단 결과를 제공했다. 에이전트가 게임 폴더에 직접 설치하거나 게임을 조작한 것은 아니다. 설치 시 `addon/ForeverCharacterExport/` 폴더를 그대로 `Interface/AddOns/`에 복사한다. `references/`, `dev/`는 런타임 의존성이 아니다.

## 첫 게임 진단 관측

사용자 첨부 `pasted-text.txt`의 단일 스냅샷을 분석했다. 수집 시작·종료 서버 시각은 모두 `1793987463`, 애드온 버전은 `0.1.0-diagnostic`이다. 캐릭터명과 퀘스트 제목 등 원문은 저장하지 않았다.

- 빌드 `1.60.1 / 70790 / 16001`. 보고서 전체의 API 결과 91개(조회 시각 포함)는 모두 `ok`. `error`, `unsupported`, `restricted` 결과는 없었다.
- 특성: 활성 그룹 1, config 310360, tree 1091, 노드 52개의 반환을 확인했다. 모든 노드의 `currentRank`와 `ranksPurchased`는 0이었다. 캐릭터 레벨과 실제 투자 상태가 제공되지 않아 이 값의 정확성은 아직 판정하지 않았다.
- 소환수: 현재 유닛 존재, 레벨 9, `deadOrGhost = false`. Pet bank 항목 10개의 구조체를 받았다. 항목에는 행동 명령과 지속 효과도 포함되므로 배운 공격 기술 10개로 해석하지 않는다. 기술책과의 대조는 남아 있다.
- 진행 퀘스트: 로그 12행 중 헤더 3개와 퀘스트 9개를 받았으며, API의 전체 퀘스트 수 9개와 일치했다. 헤더의 `isCollapsed = true` 때문에 현재 수집기는 보수적으로 `logCoverage = not_collected`를 표시했다. 이것은 API 실패나 확인된 누락을 뜻하지 않는다. 헤더를 편 결과와의 비교가 필요하다.
- 완료 퀘스트: ID 88개를 받았다. 완료 전후 비교와 기록 범위 검증은 남아 있다.
- 원거리: 슬롯 ID 18, 표시 여부 true를 받았다. 실제 장착 아이템은 구현상 `not_collected`다.

이 자료로 해당 조건에서 API 반환과 텍스트 보고서 생성을 확인했다. 실제 UI와 값의 일치, 다른 캐릭터 상태, 전투 제한, 캐시 동작은 아직 검증하지 않았다. 보고서의 `runtimeVerified = false`는 현재 코드의 고정값이며 이 단일 관측으로 전체 검증 완료로 바꾸지 않는다.

## 행동 단축바 관측 (0.2.0, 2026-11-07, 사냥꾼 12레벨 1회)

- `HasAction`, `GetActionInfo`, `C_ActionBar.GetActionBarPage`, `C_Spell.GetSpellName`, `C_Item.GetItemNameByID`, `GetPetActionInfo`가 모두 동작했다(`unsupported` 0). `HasAction`은 불리언을 돌려줘서 nil 노트는 나오지 않았다.
- 슬롯 32개(스킬 28, 아이템 4)가 이름과 ID로 나왔고 이름 조회 실패는 0이었다. 채워진 슬롯은 1-12, 13-24, 25-36, 49-60, 61-72 묶음에 있었고 37-48과 73-120은 비었다. 이 번호가 화면의 어느 바인지는 대조하지 않았다.
- 소환수 바: 첫 실행에서는 공격/따르기/이동/대기와 태세가 `PET_ACTION_*`, `PET_MODE_*` 원시 키로 나왔다. `isToken`이 `true`가 아니라 숫자 `1`로 오기 때문이었고, 진리값 판정으로 바꾼 뒤 재실행에서 `공격`, `따르기`, `이동 지역 선택`, `대기`, `공격적`, `적극적`, `방어적`, `수동적`이 번역된 이름으로 나왔다(슬롯 4는 `포효`, 자동시전 켜짐; 슬롯 6은 비어 있음). 종류와 같은 `subType=spell` 중복 출력은 사라졌다.
- 매크로·`flyout` 슬롯은 이 캐릭터에 없어서 확인하지 못했다.

## 이전 버전 사용법

설치: **게임을 완전히 종료**한 뒤 `addon/ForeverCharacterExport/` 폴더를 `Interface/AddOns/`에 복사(기존 폴더 교체)하고 게임을 다시 시작한다. 이번 버전은 TOC에 파일과 `SavedVariablesPerCharacter`가 추가됐고, 클라이언트는 TOC 목록과 저장 변수 선언을 시작할 때만 읽을 수 있어 `/reload`로는 새 파일이 로드되지 않을 수 있다.

- `/fce` 또는 미니맵 버튼 왼쪽 클릭으로 창을 열고 닫는다(기본 동작). 상단 헤더에는 애드온 버전과 **Result**(결과), **Settings**(설정) 탭이 표시된다. 헤더를 드래그해 창을 옮기고 오른쪽 아래 손잡이를 드래그해 크기를 조절한다. 어느 탭에서든 `Esc`로 창을 닫는다.
- **Result**에서는 **Export**로 새 보고서를 수집한다. 읽기 전용 결과 상자의 텍스트는 **Select All**로 전체 선택하고 `Ctrl+C`로 복사한다. 은행, 비행 경로, 배운 전문기술 제작법을 수집하는 데 필요한 조치가 있으면 일반 보고서, 원본 진단, 직전 보고서의 결과 아래에 안내 배너가 표시된다. 안내에 따라 은행 창, 비행 조련사 지도, 해당 전문기술 제작 창을 열어 데이터를 수집한다. 저장된 스냅샷은 해당 창을 닫은 뒤에도 내보낼 수 있다.
- **Settings**의 스크롤 목록에서 구역별 수집 여부를 바꾼다. 최근 수집 상태에 마우스를 올리면 툴팁에서 상세 상태와 사유(있는 경우)를 볼 수 있다. 상세 수준을 지원하는 구역은 **Summary**(요약)와 **Full**(전체)을 전환한다. **Professions**(전문기술)는 **Reagents**(재료)와 **Summary**(요약)를 전환하고 최대 제작법 수를 `15/50/100/200` 중에서 고른다.
- **Report Tools**에서 **Raw Diagnostics**(`/fce diag`)는 새로 수집한 원본 Lua 진단 덤프를 표시한다. 덤프가 아주 크면 클라이언트가 잠시 멈출 수 있다. **Last Report**(`/fce last`)는 이번 접속에서 마지막으로 수집한 보고서를 다시 표시한다. **Played Time**(`/fce played`)으로 플레이 시간을 요청한 뒤 채팅에 응답이 오면 다시 내보낸다.
- **Minimap**의 **Left-click**으로 창 열기/닫기와 즉시 내보내기를 전환한다. **Hide Button**/**Show Button** 또는 `/fce button`으로 미니맵 버튼을 숨기거나 표시한다. 미니맵 버튼 오른쪽 클릭은 **Settings**를 연다. `/fce export`는 즉시 수집하고 결과를 표시한다.
- UI 기본 언어는 영어(`enUS`)이며 `enGB`도 영어를 사용한다. WoW 클라이언트 언어가 `koKR`, `zhCN`, `zhTW`, `deDE`, `frFR`, `esES`, `esMX`, `ptBR`, `ruRU`, `itIT`이면 해당 언어로 자동 표시된다. 내보낸 보고서는 사람과 AI가 일관되게 읽을 수 있도록 제목과 안내 문구를 영어로 통일한다. 게임에서 가져온 이름은 클라이언트 언어로 표시될 수 있다.

## 추가 게임 검증

모든 항목은 아직 게임에서 확인하지 않았다. 확인한 뒤 결과를 이 문서의 관측 절에 추가한다.

1. 로드 오류 없음, 미니맵 버튼 표시·드래그·위치 저장(재접속 후 유지), `/fce`로 창이 열리고 전체 선택·`Ctrl+C`·긴 텍스트 스크롤이 되는지.
2. 보고서 머리에 실제 빌드 번호가 표시되는지. 다른 빌드에서도 구역이 정상 수집되는지.
3. 구역마다 `unsupported`/`error`가 몇 개인지 `coverage`에서 확인하고, 그 목록이 이 애드온이 실제로 읽지 못하는 API의 전부다. 같은 목록을 이 문서의 구역표와 대조한다.
4. 장비: 원거리 무기(슬롯 18)가 출력되는지, 빈 슬롯 표시, 내구도. 화살 슬롯(`AmmoSlot`) 유무.
5. 가방: 슬롯 합계가 실제와 같은지(추가 가방 포함), 탄약 합계(716발 등).
6. 퀘스트: 진행 중 목표 진행률이 화면과 일치하는지, 완료 대기(`READY TO TURN IN`) 표시, 접힌 헤더에서도 `log coverage: ok`인지, 완료 ID 목록의 개수.
7. 특성: `points: N spent / M available`이 특성창과 일치하는지. 0투자일 때 `no talents purchased` 문구는 화폐 조회 성공 시에만 나와야 한다.
8. 주문서·소환수: 사냥꾼 기술 이름/랭크, 소환수 행복도 원시값, 소환수 주문서 분류(명령/태세/기술/지속), 마구간.
9. 기술·평판·화폐: 접힌 헤더가 있을 때 `INCOMPLETE`로 표시되는지, 약초채집/무두질/무기 숙련도가 나오는지.
10. 저장 스냅샷: 은행을 열고 닫은 뒤 보고서에 `[stale snapshot captured ...]`가 나오는지, 비행 조련사 지도를 연 뒤 알려진 노드가 나오는지, 재접속 후에도 유지되는지, 플레이 시간 이벤트.
11. 전투 중 내보내기: 비밀 값이 `restricted`로만 나오고 값이 새지 않는지.
12. `/fce last`는 새 수집 없이 STALE 표시를 붙이고, 재접속 직후에는 이번 접속에서 수집한 스냅샷이 없다고 안내하는지.
13. 행동 단축바(`actionbars`): `HasAction`/`GetActionInfo`/`GetMacroInfo`가 Forever에 있는지(`unsupported`가 아닌지), 빈 슬롯 판정(`HasAction`이 false인지 nil인지; nil이면 보고서에 노트가 붙는다), 스킬·아이템·매크로 이름과 ID가 화면과 일치하는지, 슬롯 번호 12칸 묶음이 화면의 어느 바에 해당하는지, 스탠스/자세 변경 시 슬롯 내용, 소환수 바(자동시전 켜짐/꺼짐, 토큰 이름).

검증 기록에는 빌드, 직업, 레벨, 소환수 상태, 전투 여부, 실행 시각, 기대값, 실제 보고서 원문을 함께 남긴다. 보고서에는 캐릭터 이름·퀘스트 제목·애드온 목록이 들어 있으므로 공유할 때 필요한 범위만 사용한다.

## 로컬 검사

프로젝트 루트에서 실행한다. 개발용 Python 패키지(Lupa)와 luacheck는 `dev/.tools/`에 있으며 게임 애드온에는 포함하지 않는다. 설치·다운로드 스크립트는 없다.

```powershell
python dev/check.py
```

2026-11-07 결과: Lupa 2.6의 Lua 5.1 컴파일러로 TOC의 Lua 20개 구문 통과, luacheck 1.2.0 경고·오류 0개, 모의 테스트 164개 통과. 코어 계약(`dev/tests/contracts.lua`)과 구역별 테스트(`dev/tests/collectors/*.lua`)로 나뉜다. 구역별 테스트는 정상·빈 값·미지원 API·제한 값·nil 반환·부분 실패를 다룬다. 각 파일이 필요한 전역은 파일 머리의 `-- luacheck: read globals ...`로 선언한다.

이 로컬 검사는 실제 WoW의 로더·UI·API 반환·보안/taint·전투 제한을 재현하지 않는다. 게임 관측 결과와 남은 검증은 위에 별도로 기록한다.

## 새 구역 6개 + UI 개편(0.4.0) 검증 상태

모의 테스트 313개 통과(`python dev/check.py`, 게임 검증 아님). 아래 "확인됨"은 사냥꾼 15레벨 `/fce` 1회(0.3.0, 2026-11-09) 결과에서 읽은 것이다.

### 사냥꾼 실측으로 확인된 것 (0.3.0 보고서)

- classstate: 형태 API(`GetNumShapeshiftForms`=0, 사냥꾼은 형태 없음), 마나 풀(`UnitPower` 현재값은 `restricted`, 최대값은 읽힘), `C_Item.GetWeaponEnchantInfo` 존재(슬롯 0/1/2 호출), `GetNumTotemSlots`=8, 추적 API 존재.
- combatdetails: 소환수 능력치 읽힘(API 52개 ok, 미지원 0).
- planning: flyout 3개(상, 야수 관리, 추적), 쿨다운 28개 확인(전부 대기 없음), 장비 쿨다운 슬롯 19개, 특성 그룹 1개, PvP 주간 상한(이번 주 5 / 지난 주 3, 시즌 최대 14)과 다음 보상 읽힘.
- legacy: 도전 카테고리 29개, 3개 트리(트리당 노드 9개), 보상 트랙 4단계. 이 캐릭터의 전문기술(무두질, 약초채집, 요리, 응급치료)과 이름이 같은 도전 카테고리는 없었다(연금술, 대장기술, 마법부여, 기계공학, 가죽세공, 재봉술 등만 있음). `GetMajorFactionData`는 통째 복사에서 `FCE_UNSUPPORTED_VALUE_TYPE`.
- professions: 창이 닫혀 있을 때 `not_collected`로 정직하게 보고함(정상).
- spelldetails: 주문 34개(능동/패시브 혼합), 설명 1개 미로딩(빈 문자열), 빈 장비 슬롯 9개.

### 게임에서 아직 확인하지 못한 것 (사냥꾼으로 가능한 것 위주)

UI 항목(렌더링, 클릭, 저장)은 모의 테스트가 배선만 증명하므로 전부 미확인이다. 자세한 순서는 작업 보고의 체크리스트 참고:

1. 창 열림/배치/한국어 글자, 체크박스·상세 버튼·크기 조절·이동, 재접속 후 위치·크기·선택 유지(클라이언트도 이름 있는 창 위치를 캐시함).
2. `GetMajorFactionData` 필드 읽기가 `ok`가 되는지(legacy "faction data" 줄).
3. 상급자(사냥꾼 교관) 창을 연 채 내보내기: `GetNumTrainerServices`, `C_Trainer.GetTrainerType`, `TRAINER_SHOW`가 이 빌드에 있는지(UNVERIFIED).
4. 전문기술 창을 연 채 내보내기(약초채집/무두질/요리/응급치료): 제작 목록, 재료, 쿨다운이 읽히는지.
5. 무기 강화 두 항목의 의미, `timeLeft` 단위.
6. 전투 중 내보내기와 창 열기/이동에서 오류·taint 없음, `restricted` 값이 새지 않는지.
7. 설명 미로딩이 잠시 뒤 재내보내기에서 읽히는지(`SPELL_TEXT_UPDATE` 수신 횟수 표시).
8. 다른 직업 전용 경로(형태/토템/연계 점수, 직업별 Legacy 카테고리 등)는 사냥꾼이 확인할 수 없음.
9. 현지화: `enUS`, `enGB`, `koKR` 및 나머지 지원 언어에서 탭, 버튼, 상태 문구가 클라이언트 언어로 표시되고 글자가 잘리지 않는지. 지원 목록 밖에서는 영어로 표시되고, 보고서 제목과 안내 문구는 클라이언트 언어와 관계없이 영어인지.
10. `Esc`로 **Result**와 **Settings**에서 각각 창을 닫을 수 있는지. 결과 상자에 포커스가 있는 상태와 없는 상태를 모두 확인한다.
11. 읽기 전용 결과 상자: 입력, 붙여넣기, 삭제를 시도해도 원문이 유지되고 전체 선택과 `Ctrl+C` 복사, 스크롤은 동작하는지.
12. 비활성 버튼: 첫 내보내기 전 **Select All**이 비활성으로 표시되고 클릭해도 동작하지 않는지. 결과가 나온 뒤 활성 스타일로 바뀌는지.
13. 상태 툴팁: **Settings**에서 상태에 마우스를 올리면 구역 이름, 상태, 제공되는 사유가 표시되고, 마우스를 떼거나 탭을 전환하면 사라지는지.
14. 수집 안내 배너: 은행, 비행 경로, 배운 전문기술 제작법에 필요한 조치가 있을 때 일반 보고서, **Raw Diagnostics**, **Last Report** 아래에 표시되는지. 안내할 조치가 없으면 숨겨지는지.

## 0.6.0 release verification

Target WoW Forever 1.60.1, build **70790**, Interface **16001**. The 70790 `version.txt` and FrameXML TOC were checked in `references/upstream/`, including the FrameXML dependency on SettingsDefinitions_Frame and the Camelot load entries. The local 71139 `version.txt` and TOCs served as comparison material. Raw diagnostics use schema `2` and `uiSourceCommit` is the pinned Blizzard UI source commit `eac30af597e5aaa43a60f6675ef5fdcea100375f`. The original API source notes are in the main workspace's `docs/api-verification.md`. [WoW entry point validation](wow-entrypoints-validation.md) · [Release metadata](release-metadata.md)

### Integrated local checks

Lua 5.1 compiled all 38 Lua files listed by the TOC. Luacheck reported zero warnings and errors. All 402 mocked tests and 9 offline release parser and packaging tests passed. The supported local Python fallback was used because the Windows `python` alias pointed to the Store.

| Role | Evidence reviewed in the integrated tree |
| --- | --- |
| 1. Metadata and packaging | `dev/tests/test_release.py` and offline `dev/prepare_release.py` for `v0.6.0`. The ZIP has one install root, intact TOC, XML, icon, and Lua files, and the exact nonblank `## 0.6.0` release-note body. CurseForge project `1787685`, game version `17053`, stable/prerelease routing, and the icon texture path are retained. |
| 2. Flight paths | `dev/tests/collectors/flightpaths.lua` covers discovery versus trainer reachability, stale snapshots, failed or disabled refreshes, and persistence across maps. |
| 3. Character, quests, and skills | Collector mocks check realm and status handling, quest objective and coverage consistency, and collapsed skill groups and detail modes. |
| 4. Storage and quest reporting | Bags, bank, and quest mocks cover Summary and Full, unavailable slots, partial title caches, and live versus stored data. |
| 5. Equipment and spell details | Equipment and Spell Details mocks cover reuse against the same snapshot, distinct detail on partial failure, and independent reads when either section runs solo. |
| 6. Legacy | Legacy mocks exercise positive result membership and ancestors, missing or partial results, unfiltered raw rows, generic completed criteria, and limits. |
| 7. Readable and raw reporting | Core and collector mocks exercise per-snapshot detail, scope and caps, guarded API states, and diagnostic counts. The runtime version uses guarded TOC metadata with an `unknown` fallback, and the benchmark verifies the report header against each TOC. |
| 8. Settings | `dev/tests/settings.lua` and `dev/tests/ui.lua` cover migration, future characters, account defaults, per-key overrides and inheritance, presets, and **Disable All → Equipment**. |
| 9. Language and result size | Locale and UI mocks cover EN/KO, account persistence, `locale auto`, English reports with unchanged client names, Unicode counts, and the captured mode and settings used by `/fce last`. |
| 10. WoW platform entry points | `dev/check.py` resolves the exact TOC callback globals, parses and executes the `Bindings.xml` actions, and tests the native Settings canvas launcher and compartment with the minimap hidden. Minimap and packaged TOC icon paths match. |
| 11. Scroll and input | UI mocks exercise range and wheel behavior, page clicks, scaled drag, release, new-result reset, focus, selection and read-only behavior. |
| 12. Verification | The cross-flow UI mock begins with migrated character settings and a retained cache, opens Settings from the compartment, sets up an equipment-only export, and exports from the minimap. It switches EN to KO, checks the captured readable and raw states through `/fce last` without another collect, checks restricted values and raw coverage, then exports through the binding. A fresh character inherits Compact and the account language with an empty in-session snapshot. |

The release parser requires exactly one top-level ATX level-two `## 0.6.0` heading matching the TOC `Version`. The release-note body must contain text before the next level-one or level-two ATX heading outside fences, or before the end of the file. The packaged `Bindings.xml` is at the add-on root and is discovered separately from the TOC list. The refreshed TGA retains `Interface\AddOns\ForeverCharacterExport\icon` for the AddOn List, the minimap, and the compartment.

### Same-fixture report sizes

The Role 13 benchmark, `python dev/measure_reports.py`, compares baseline `22fcff0aa8edd802e32f228ed0677b1e38aecf5f` with 0.6.0 using the same synthetic level-36 Hunter in a mocked `koKR` client with bilingual names. The eight enabled sections are Character, Equipment, Bags, Bank, Quests, Spells, Skills, and Spell Details. Inputs include 8 active and 180 completed quests with a partial title cache, 23 occupied carried slots in five bags, 16 bank stacks in two cached tabs, 11 skill rows plus four headers, seven equipped slots including ammo, and six spells. The fixture supplies the same restricted health value, denied bag read and API error, and each tree's own TOC version through the same metadata API mock. The baseline uses its fixed built-in output for Equipment, Bags, Bank, Quests, and Skills in both modes. The mode is explicitly selected wherever supported.

| Mode | Baseline lines | 0.6.0 lines | Line reduction | Baseline characters | 0.6.0 characters | Character reduction |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Summary | 476 | 282 | 40.76% | 21,406 | 13,715 | 35.93% |
| Full | 493 | 488 | 1.01% | 21,963 | 20,393 | 7.15% |

Lines are LF-delimited, with no extra line for a terminal LF. Characters are Unicode code points decoded from UTF-8, including newlines. The reduction uses the matching baseline for each mode. All four reductions fall below the 50–70% target on this fixture. The repository search found no actual level-19 raw capture for a live benchmark.

### Pending on build 70790

The Windows process list showed no WoW or Battle.net session. Install checks in the Blizzard registry and uninstall entries, Program Files, common user install locations, and the mounted data drive found no WoW executable or `.build.info`. All 0.6.0 client checks below remain pending. The historical observations above are from earlier builds of the add-on.

1. **Install and migrate.** With the client closed, replace the add-on folder and keep the existing `WTF` folder. Restart WoW. Verify the AddOn List and report show `0.6.0` and the correct build. Check `Category-koKR`, localized title and notes, empty Group handling, and the same refreshed icon in the AddOn List, minimap, and compartment. Upgrade with an existing character and verify section choices, recipe settings, window location and size, minimap position and click action, and bank, flight-path, profession, and played-time snapshots. Change account defaults, then compare an existing character, a new character, and a character with explicit overrides. Repeat after relog and test inheritance and equipment-only export.
2. **Collect and reopen.** Compare Compact, Standard, Full, and selected solo sections. Open and close the bank, flight master map, and each relevant crafting window, then compare live and stale cache markers and timestamps. Repeat after `/played` and relog. Inspect Raw Diagnostics for distinct empty, unsupported, not collected, error, restricted, cached, disabled, and reduced-scope cases. Change settings between capture and `/fce last`; check that it uses the captured options, preserves readable versus raw mode, and clears on UI/client reload. If a level-19 raw capture becomes available, retain its provenance and record its sizes separately from the synthetic comparison.
3. **Compare Legacy with the native window.** Compare Full with Legacy set to All against the Legacy Challenges window after an empty search settles, with a search active, and immediately after a loading screen. Capture Relevant and Raw in each state. Record the positive Blizzard result IDs and ancestors, missing or partial coverage, differences from the visible UI, completed criteria grouping for partial Exploration data, and criterion caps. The pinned source supplied no independent Exploration category IDs, so completed criteria grouping is generic.
4. **Compare collector output to the client.** Follow the earlier collector checklist and confirm the spell school labels on actual spells, plus the boundaries between active pet and stable rows, with and without a summoned pet and with the stable open and closed. Change tracking selections and filters, compare the minimap with class state output, and export inside and outside combat. Look for restricted reads, Lua errors, taint, and any changes to protected UI state.
5. **Exercise platform inputs and locale.** Check one Settings canvas and one compartment item at login and after `/reload`. Open the canvas via **Esc → Options → AddOns** and verify **Open Export Settings** opens the existing settings view. Hide the minimap button and test compartment primary activation and right-click, then repeat with minimap left-click set to immediate export. Assign and clear both localized keybindings and test them in and out of combat. Check EN and KO, case-insensitive locale selection, `locale auto`, tooltip refresh, post-locale launcher text, AddOn List category and title, and any native Settings or Keybindings label cache before and after `/reload`. Repeat after changing the actual client language through Battle.net and restarting WoW. [WoW entry point validation](wow-entrypoints-validation.md)
6. **Verify scrolling and focus.** In readable report, raw report, Settings, and a long action banner, check the wheel, track page clicks, and thumb drag under scaled UI, including mouse release outside the frame. Check hidden tracks when content fits, clipping and geometry during resize, and top reset for new report and raw views. Try **Select Text**, `Ctrl+C`, typing, paste, and deletion in the read-only result. Test `Esc` on both tabs, with and without edit focus, and when opened over native Settings.
