# Roblox 먹이사슬 게임 한국어 개발 계획

이 문서는 사용자가 읽기 위한 한국어판입니다.

- 실제 실행 기준 원문: `.omo/plans/roblox-food-chain.md`
- 프로젝트 루트: `D:\develop\game\roblox`
- 상세 전투·플레이·경제 계약 승인일: 2026-07-30
- 상세 전투·결정론적 QA 계약: `.omo/drafts/roblox-food-chain-gameplay-scenarios.md`
- 상세 한국어 계약: `.omo/drafts/roblox-food-chain-player-economy-contract.ko.md`
- 영문 원문과 충돌할 경우 명령어, 파일 경로, 수치, 작업 번호는 영문 원문을 기준으로 합니다.
- 한국어판과 영문판은 작업 번호 1-23 및 최종 검증 F1-F4가 서로 대응합니다.
- 필수 고정밀 검토가 통과하면 이 계획은 멈춥니다. 작업 1은 사용자가 이후에 실행을 명시적으로 요청한 경우에만 시작합니다.

## 실행 전 환경·문서 인계 게이트

Roblox 공식 절차상 Studio 사용에는 계정 로그인이 필요합니다. 이후 실행
요청 전에 오너가 이 컴퓨터의 Studio에 한 번 로그인해야 하며, 이는 제품
결정이나 코딩·QA 작업이 아니라 공개된 환경 사전조건입니다. Codex는 계정
자격 증명을 요청·열람·저장·자동 입력하지 않습니다. 로그아웃 상태이면 작업
1은 기능 개발 전에 `OWNER_STUDIO_REAUTH_REQUIRED`로 멈춥니다. 로그인 뒤의
로컬 파일 실행, MCP 활성화·연결, 스크립트형 사전 QA는 Codex가 담당합니다.

권위 문서 인계는 다음 일곱 매핑만 사용합니다.

| 원본 | 대상 |
| --- | --- |
| `C:\Users\sdj11\Desktop\bitget\.omo\roblox-food-chain-plan-ko.md` | `D:\develop\game\roblox\PLAN_KO.md` |
| `C:\Users\sdj11\Desktop\bitget\.omo\plans\roblox-food-chain.md` | `D:\develop\game\roblox\.omo\plans\roblox-food-chain.md` |
| `C:\Users\sdj11\Desktop\bitget\.omo\drafts\roblox-food-chain.md` | `D:\develop\game\roblox\.omo\drafts\roblox-food-chain.md` |
| `C:\Users\sdj11\Desktop\bitget\.omo\drafts\roblox-food-chain-planning-brief.md` | `D:\develop\game\roblox\.omo\drafts\roblox-food-chain-planning-brief.md` |
| `C:\Users\sdj11\Desktop\bitget\.omo\drafts\roblox-food-chain-gameplay-scenarios.md` | `D:\develop\game\roblox\.omo\drafts\roblox-food-chain-gameplay-scenarios.md` |
| `C:\Users\sdj11\Desktop\bitget\.omo\drafts\roblox-food-chain-player-economy-contract.ko.md` | `D:\develop\game\roblox\.omo\drafts\roblox-food-chain-player-economy-contract.ko.md` |
| `C:\Users\sdj11\Desktop\bitget\.omo\roblox-food-chain-project-status.md` | `D:\develop\game\roblox\PROJECT_STATUS.md` |

계획 확정 단계에서 이를 동기화하고 SHA-256을 확인하며, 작업 1이 다시
검증합니다. Git이 없고 위 일곱 계획 경로 외 제품 파일이 없는 대상만
오래된 문서를 무손실 교체할 수 있습니다. 기존 바이트를
`<attemptDir>/task-1-handoff-backup/<oldSha256>/<targetRelativePath>`에
백업하고 백업 해시를 확인한 뒤 같은 볼륨 임시 파일로 원자 교체합니다.
`.git` 또는 허용 목록 밖 제품 파일이 있으면 `HANDOFF_TARGET_DIRTY`로
중단하고 아무것도 덮어쓰지 않습니다.

## 한눈에 보기

### 만들 게임

6-12명의 플레이어가 하나의 서버에서 다음 두 단계를 반복하는 3인칭 Roblox 게임입니다.

1. 1페이즈, 210초
   - 맵을 돌아다니며 무료 재료를 수집합니다.
   - 중앙의 4면 제단에서 재료 두 개를 조합합니다.
   - 직접 공격이나 체력 피해는 없습니다.
   - 함정, 밀치기, 감속, 보호, 속임수, 재료 도둑질로 제단을 경쟁합니다.
2. 전환, 10초
   - 남은 원재료를 정리하고 완성한 조합만 확정합니다.
   - 모든 참가자를 하나의 전투 경기장으로 이동시킵니다.
3. 2페이즈, 180초
   - 수동 전투 방식의 개인전입니다.
   - 사망 후 계속 부활하며 점수를 겨룹니다.
   - 처치 2점, 조건을 만족한 도움 1점입니다.

대기 20초와 결과 20초를 포함한 정상 한 판은 총 440초, 즉 7분 20초입니다.

### 핵심 인벤토리

- 원재료 가방: 겹치지 않는 6칸
- 완성 조합: 액티브 2칸, 패시브 슬롯 없음
- 1페이즈 도구: 장착 종류 1개
- 2페이즈 공용 유틸리티: 무료 종류 1개

### 수익화 원칙

유료 1페이즈 도구 재고를 사용해 더 좋은 조합을 완성하고 2페이즈로 진입하는 것은 허용합니다.

허용되는 유료 요소:

- Seal Charm, Thief Glove, Decoy Offering, Push Plate의 확정 수량 재고 묶음
- 제단, 도구, 함정, 효과음, 애니메이션 등의 외형
- 확정 구성의 코스메틱 상품

유료 도구의 제한:

- 모든 유료 도구는 플레이만으로도 획득할 수 있어야 합니다.
- 사용 성공 시 지정된 재고 1개를 소모합니다.
- 도구별 재사용 대기시간과 전체 8초 도구 잠금이 적용됩니다.
- 구매, 재접속, 중복 재고로 재사용 대기시간을 초기화할 수 없습니다.
- 효과가 더 강한 유료 버전이나 무작위 결과를 판매하지 않습니다.
- 2페이즈에서는 유료 도구가 비활성화됩니다.

금지되는 유료 요소:

- 재료 또는 완성 조합 직접 판매
- 가방·조합 슬롯 판매
- 제작 속도 판매
- 2페이즈 공격력, 체력, 유틸리티 성능, 부활, 쿨다운 우회
- 유료 랜덤 상자, 가챠, 무작위 품질

## 개발 범위

### 반드시 포함

- `D:\develop\game\roblox`에 로컬 Git과 Rojo 기반 프로젝트를 구성합니다.
- Rojo 7.7.0, StyLua 2.5.2, Selene 0.31.0을 고정합니다.
- strict Luau, 데이터 기반 밸런스 설정, 반복 가능한 PowerShell 명령을 사용합니다.
- 4개 수집 구역, 72개 재료 소켓, 4면 중앙 제단, 12개 전투 스폰을 만듭니다.
- 재료 10종과 액티브 조합 10종을 구현합니다.
- 데스크톱, 게임패드, 가로형 모바일 조작을 지원합니다.
- 서버가 라운드, 아이템, 제작, 쿨다운, 피해, 점수, 보상, 저장, 구매 지급을 결정합니다.
- 영구 재화, 승리 기록, 설정, 코스메틱, 유료 도구 재고, 영수증의 저장 의미를 로컬 `UpdateAsync` 호환 백엔드에서 검증합니다. 실제 Roblox cloud DataStore 연결은 미게시 후보 이후의 별도 승인 단계입니다.
- HUD, 상점, 결과 화면, 설정, 한국어·영어 문자열, 접근성 옵션을 만듭니다.
- 자동 규칙 테스트, 6·8클라이언트 Studio 테스트, 12인 시뮬레이션, 네트워크 지연 테스트를 수행합니다.

### 절대 포함하지 않음

- 1페이즈 직접 공격, 체력 피해, 사망
- 자동 공격, 타깃 고정, 유도 근접 공격, 처형
- 긴 경직, 완전 투명화, 유료 부활
- 클라이언트가 결정하는 피해, 아이템, 점수, 보상, 구매 지급
- 조용히 아이템을 교체하거나 중복 생성될 수 있는 상태 변경
- 다른 Roblox 게임의 맵, 코드, 모델, 사운드, 썸네일, 브랜드 복제
- 사용자 승인 없는 운영 서버 게시, 라이브 DataStore, 실제 상품 ID 활성화

## 고정 게임 규칙

### 라운드 시간

| 상태 | 시간 | 내용 |
| --- | ---: | --- |
| 대기 | 20초 | 이전 결과, 도구와 유틸리티 선택 |
| 1페이즈 시작 | 30초 | 재료 등장, 직접 공격과 피해 잠금 |
| 1페이즈 본 구간 | 150초 | 수집, 제작, 비피해 경쟁 |
| 1페이즈 광란 | 30초 | 재료 리스폰과 나침반 갱신 가속 |
| 전환 | 10초 | 제작 원자적 정리, 원재료 제거, 전장 이동 |
| 2페이즈 | 180초 | 부활형 점수 개인전 |
| 결과 | 20초 | 보상, 순위, 빌드 표시 |

### 재료와 조합

재료 10종:

`Claw`, `Fang`, `Venom`, `Shell`, `Bone`, `Meat`, `Wing`, `Eye`, `Tail`, `Berry`

MVP의 모든 조합은 액티브입니다:

| 조합 | 재료 | 효과 | 쿨다운 |
| --- | --- | --- | ---: |
| Predator | Claw + Fang | 최대 18스터드 돌진, 첫 대상 18 피해 | 9초 |
| Serpent | Fang + Venom | 즉시 12 피해와 4초간 독 8 피해 | 10초 |
| Bulwark | Shell + Bone | 1.5초 전방 피해 70% 감소 후 6 피해 밀치기 | 14초 |
| Brute | Meat + Bone | 9스터드 범위 16 피해와 넉백 | 12초 |
| Raptor | Wing + Claw | 22스터드 대시, 첫 대상 15 피해 | 9초 |
| Tracker | Eye + Tail | 70스터드 내 최근접 적 5초 표시, 다음 공격 +6 | 16초 |
| Turtle | Shell + Berry | 임시 보호막 24를 4초간 획득하고, 만료 시 보호막이 남아 있으면 체력 8 회복 | 18초 |
| Scavenger | Meat + Berry | 4초 동안 체력 16 회복, 피해를 받으면 남은 회복 취소 | 18초 |
| Stalker | Eye + Venom | 80스터드 내 체력 40% 미만 적을 6초간 표시하고 다음 기본 공격에 3초간 독 피해 6 추가 | 18초 |
| Swift | Wing + Tail | 4초간 이동 속도 +15%, 대시 거리 +4스터드, 대시 쿨다운은 초기화하지 않음 | 16초 |

플레이어는 정확히 두 개의 액티브 슬롯을 가지며 실제 점유는 0-2개입니다.
전환 때 빈 슬롯은 그대로 잠기고 무료 대체 조합을 주지 않습니다. MVP에는
패시브 조합이나 패시브 슬롯이 없습니다.

### 조합 슬롯이 가득 찬 상태의 제작

액티브 조합 두 개를 가진 상태에서도 새 조합을 만들 수 있습니다.
제작이 성공하면 재료 두 개는 즉시 소모되고 다음 세 가지 중 하나를
10초 안에 선택합니다.

1. 기존 액티브 1번을 삭제하고 새 조합을 장착
2. 기존 액티브 2번을 삭제하고 새 조합을 장착
3. 방금 만든 새 조합을 삭제하고 기존 두 개를 유지

삭제된 조합은 맵에 떨어지지 않고 재료·코인·재고로 환급되지 않으며
그대로 사라집니다. 선택 중에도 이동할 수 있지만 다른 제작은 시작할
수 없습니다. 시간 초과나 전환은 새 조합만 삭제해 기존 빌드를
보호합니다. 접속 종료는 새 조합을 먼저 삭제한 뒤 DNF 정리가 기존
두 조합을 포함한 해당 플레이어의 모든 라운드 전용 상태를 삭제합니다.

### 2페이즈 공용 유틸리티

모든 플레이어가 무료로 같은 성능을 사용합니다.

| 유틸리티 | 효과 | 쿨다운 |
| --- | --- | ---: |
| Rush Boots | 4초 동안 이동 속도 +12% | 35초 |
| Guard Shell | 4초 동안 임시 보호막 15 | 40초 |
| Cleanse Herb | 독·감속·추적 제거, 2초간 새 감속 50% 감소 | 45초 |
| Recovery Meat | 1.5초 채널 후 체력 15 회복, 피해 시 취소 | 45초 |
| Smoke Veil | 추적과 이름표를 3초간 숨김 | 40초 |

## 승인된 상세 규칙

### 기본 공격과 대시

| 단계 | 피해 | 시작 | 선딜레이 | 판정 시간 | 다음 입력 접수 |
| --- | ---: | ---: | ---: | ---: | --- |
| 1타 | 9 | 0.00초 | 0.18초 | 0.10초 | 2타 0.28-0.50초 |
| 2타 | 9 | 0.50초 | 0.20초 | 0.10초 | 3타 0.80-1.05초 |
| 3타 | 14 | 1.05초 | 0.25초 | 0.12초 | 없음 |

- 버튼을 누를 때만 다음 타격이 이어지며 길게 누른 자동 공격은 없습니다.
- 한 타격은 서버가 7.5스터드, 전방 70도, 높이 차이 4.5스터드, 시야 조건 안에서 정확히 한 명만 선택합니다.
- 타깃 고정, 조준 보정, 유도, 기본 공격 다중 적중은 없습니다.
- 다음 1타 가능 시각은 1타만 사용 시 0.90초, 2타까지 사용 시 1.80초, 3타까지 사용 시 2.70초입니다.
- 100HP 대상에게 기본 공격을 모두 맞히면 약 8.3초에 처치합니다.
- 공용 대시는 12스터드를 0.24초에 이동하고 2페이즈에서 첫 0.12초만 무적이며, 회복 0.38초와 쿨다운 6초를 사용합니다.
- 1페이즈 대시는 이동용으로 허용하지만 공격 판정, 전투 무적, 함정 면역은 없습니다.
- 2페이즈 자발적 점프는 클라이언트와 서버에서 끄며 중력, 경사로, 낙하, 서버 밀침은 유지합니다.

### 서버 전투 판정

- 서버의 60Hz 정수 틱 코디네이터 하나가 입력 접수, 이동 판정, 피해 묶음, 사망, 점수를 순서대로 처리합니다.
- 같은 틱에 확정된 공격은 피해 적용 전 생존 상태를 함께 사용하므로 양쪽 동시 처치가 가능합니다.
- 클라이언트는 행동 ID, 순서 번호, 시각, 카메라 방향만 보내며 대상·피해·점수·쿨다운은 보내지 않습니다.
- 지연 보정은 `clamp(RTT/2+50ms,100ms,150ms)`이며 현재 시야, 스폰 보호, 대시 무적은 과거 판정을 거부할 수 있습니다.
- 사망 후 3.5초에 부활합니다. 일반 스폰 보호는 3초, 안전 스폰이 없을 때는 5초입니다.
- 서버가 승인한 공격·대시·액티브·유틸리티만 실행 직전에 스폰 보호를 해제합니다.

### 점수와 보상

- 사망 한 번에는 KO 1명과 도움 최대 1명만 인정하여 최대 3점만 생성합니다.
- KO 자격은 직전 8초의 플레이어 유효 피해를 기준으로 `D >= max(20, 0.25*T)`, 도움은 `D >= max(20, 0.20*T)`를 사용합니다.
- KO는 2점, 도움은 1점이며 환경 사망은 자격 있는 기여자가 없으면 KO를 만들지 않습니다.
- 보상 최대는 `15+10+10+24+30+6=95코인`입니다.
- 6-12명으로 시작한 유효 경기에서 결과까지 연결을 유지하고 서버 활동 90초 이상이며, `첫 빈 슬롯 조합 1개+유효 피해 25` 또는 `유효 피해 100`을 만족해야 보상 자격을 얻습니다.
- 자격 있는 완주자는 `max(30,계산 보상)`을 받아 가장 비싼 60코인 재고도 두 판 안에 살 수 있습니다.
- 재고 1개 권장 가격은 Seal 45, Thief 60, Decoy 45, Push 45코인입니다.
- 연결이 끊긴 플레이어는 그 판에 다시 들어오거나 보상을 받을 수 없고 다음 판을 기다립니다.

### 상태와 UI 구조

- 서버 전역 단계, 플레이어 개인 상태, UI 오버레이를 분리합니다.
- 레시피, 가방 교체, 조합 교체, 상점 오버레이는 서버 라운드 시간을 멈추지 않습니다.
- 가방이 가득 찬 픽업은 8초 동안 교체할 칸을 고르게 하지만 월드 픽업을 예약하지 않습니다. 확인 순간 거리·픽업 버전·가방 버전을 원자적으로 다시 검사합니다.
- 이미 장착한 조합은 제단 채널 전에 거절합니다.
- 제단은 4면, 면 임대 3초, 제작 채널 2.5초, 대기열 없음입니다. 자발 취소 뒤 1.25초 동안 다시 점유할 수 없습니다.
- 적대적 밀침으로 제작이 한 번 취소되면 8초 안에 시작한 다음 제작 1회는 플레이어 강제 이동으로 취소되지 않습니다.

## 검증 방식

모든 기술 검증은 Codex가 실행합니다.

정적 검사와 빌드:

```powershell
rokit install
stylua --check src tests
selene src tests
rojo sourcemap default.project.json --output sourcemap.json
rojo build default.project.json --output build/food-chain.rbxlx
```

Studio 검증:

- 이후 이 계획에서 `Studio MCP`라고 쓰는 모든 검증은 CLI-first 계약을 뜻합니다. 먼저 `scripts/open-studio.ps1 -Place <절대 rbxlx 경로> -Commit <기대 SHA> -Lane <lane>`가 정확한 `RobloxStudioBeta.exe --task EditFile --localPlaceFile "<절대 rbxlx 경로>"` 프로세스를 시작하고 요청한 SHA·lane의 활성 Edit 세션을 기다립니다. 그 다음에만 MCP의 `list_roblox_studios`와 `set_active_studio`로 이미 열린 세션에 붙습니다. MCP는 Studio를 시작하거나 파일을 열지 않습니다.
- `tests/TestRunner.server.luau`를 실행합니다.
- 플레이 테스트 시작·중지, 콘솔 검사, 캐릭터와 입력 조작, 스크린샷 수집을 자동화합니다.
- 실제 Studio 서버에서 6명과 8명 세션을 실행합니다.
- Studio 로컬 클라이언트 제한을 보완하기 위해 12명 규칙·부하를 결정론적 시뮬레이션으로 검사합니다.
- 50ms와 150ms 송수신 지연을 적용합니다.
- 데스크톱, 게임패드, 휴대폰 가로, 태블릿 가로 화면을 검사합니다.

사용자가 마지막에 확인할 항목:

- 실제 휴대폰·태블릿·저사양 PC 조작감
- 실제 계정 구매와 지급 확인
- 실제 12명 비공개 베타
- 주관적인 재미, 타격감, 밸런스
- 운영 서버 공개 승인

## 실행 순서

### Gate 0

- 작업 1에서 경로, Git, 도구 버전, Roblox Studio MCP 연결을 먼저 증명합니다.

### 1차 개발

- 작업 2-6: 프로젝트 구조, 공용 계약, 맵, UI 기반, 3인칭 입력

### 2차 개발

- 작업 7-13: 라운드, 재료, 인벤토리, 제작, 1페이즈 도구, 전투, 2페이즈 점수

### 3차 개발

- 작업 14-19: 조합 능력, 전체 UI, 경제, 저장, 수익화, 시각·음향

### 4차 개발

- 작업 20-23: 분석, 밸런스, 보안, Studio QA, 미게시 로컬 후보 준비

## 작업 의존성

`선행 작업`은 직접 의존성이고 `주요 후속 작업`은 그 정확한 역관계입니다.
차수는 순서 표식일 뿐이며, 실행기는 파일 책임이 겹치지 않음을 별도로 증명하지
않는 한 순차 실행합니다.

| 작업 | 선행 작업 | 주요 후속 작업 |
| ---: | --- | --- |
| 1 | 없음 | 2 |
| 2 | 1 | 3-6, 17 |
| 3 | 2 | 7-14, 16-18, 20 |
| 4 | 2 | 8, 10-13, 19, 22 |
| 5 | 2 | 15, 19, 22 |
| 6 | 2 | 12-15, 22 |
| 7 | 3 | 8-13, 15-17, 20-23 |
| 8 | 3, 4, 7 | 9, 10, 15, 20-23 |
| 9 | 3, 7, 8 | 10, 11, 15-18, 21-23 |
| 10 | 3, 4, 7-9 | 11, 13-16, 20-23 |
| 11 | 3, 4, 7, 9, 10 | 15-18, 20-23 |
| 12 | 3, 4, 6, 7 | 13-15, 20-23 |
| 13 | 3, 4, 6, 7, 10, 12 | 14-16, 20-23 |
| 14 | 3, 6, 10, 12, 13 | 15, 19-23 |
| 15 | 5-14 | 18-20, 22, 23 |
| 16 | 3, 7, 9-11, 13 | 17, 18, 20, 21, 23 |
| 17 | 2, 3, 7, 9, 11, 16 | 18, 20-23 |
| 18 | 3, 9, 11, 15-17 | 20-23 |
| 19 | 4, 5, 14, 15 | 22, 23 |
| 20 | 3, 7, 8, 10-18 | 21-23 |
| 21 | 7-14, 16-18, 20 | 22, 23 |
| 22 | 4-15, 17-21 | 23 |
| 23 | 7-22 | F1-F4 |

## 세부 작업

### 작업 1. 작업 폴더와 도구 확인

- 구현: 위 표의 일곱 문서를 Git 초기화 전에 정확히 인계합니다. 누락 대상은 바이트 복사하고, 오래된 대상은 루트가 Git 없음·계획 전용 허용 목록임을 확인한 경우에만 기존 바이트를 old SHA-256 경로에 백업·검증한 뒤 같은 볼륨 임시 파일로 원자 교체합니다. 그 외에는 `HANDOFF_TARGET_DIRTY`로 덮어쓰기 없이 실패합니다. 모든 매핑·이전/새 해시·백업 경로를 증거에 남기고 `D:\develop\game\roblox`에서 Git을 초기화해 최신 일곱 문서를 추적합니다. 최소 `rokit.toml`, `scripts/bootstrap.ps1`, `scripts/open-studio.ps1`, `scripts/run-studio-multiplayer.ps1`, `tests/bootstrap/StudioMultiplayerHarness.server.luau`, `README.md`, `docs/EXTERNAL_RESOURCES.md`, 로컬 전용 Rojo 스모크 fixture를 만들고 고정 도구를 확인합니다. `open-studio.ps1`는 절대 장소 경로·커밋·lane 검증과 정확한 CLI 실행을 소유하고, `run-studio-multiplayer.ps1`와 재사용 harness는 작업 22·23·F3가 그대로 호출할 유일한 다중 클라이언트 판정기입니다. 오너 로그인 상태만 확인하고 자격 증명에는 접근하지 않습니다. 작업 1 구현을 먼저 커밋해 `$bootstrapSha=git rev-parse HEAD`를 확정하고 `build/bootstrap-smoke.rbxlx`를 만든 뒤 `scripts/open-studio.ps1 -Place (Resolve-Path build/bootstrap-smoke.rbxlx) -Commit $bootstrapSha -Lane task-1`로 정확한 로컬 파일과 SHA의 Edit 세션을 엽니다. 추적 파일 수정이 필요하면 새 작업 1 커밋을 만들고 새 SHA에서 작업 1 QA 전체를 다시 시작합니다. MCP는 파일을 열지 않습니다. Codex가 필요하면 Studio UI 자동화로 `Enable Studio as MCP server`를 켜고 `cmd.exe /c %LOCALAPPDATA%\Roblox\mcp.bat`를 연결하며 필요한 재시작 뒤 녹색 연결·`list_roblox_studios`·활성 인스턴스를 확인합니다. 그 인스턴스에서 `FOOD_CHAIN_MCP_OK`를 실행합니다. 재사용 harness가 `StudioTestService:ExecuteMultiplayerTestAsync(N,"bootstrap-N")`를 `N=6,8`에 각각 실행합니다. 준비 gate는 내부 60초·watchdog 75초 안에 서버의 `Players`가 정확히 N명이고 서로 다른 N개 `UserId`에서 준비가 한 번씩 도착하며 추가·중복 준비와 프로젝트 오류가 0건인지 확인합니다. 60/75초는 준비 완료까지만 적용되고 뒤의 경기 시나리오를 제한하지 않습니다. `finishOnce`는 요청한 case 전체가 성공하거나 실패할 때만 `EndTest`를 정확히 한 번 호출합니다. bootstrap은 준비 완료를 case 완료로 보고 정확히 `{status="FOOD_CHAIN_BOOTSTRAP_OK",case="bootstrap-N",expectedPlayers=N,serverPlayers=N,readyClients=N,uniqueUserIds=N,projectErrors=0}`를 반환합니다. 준비·시나리오·프로세스 제한 또는 오류가 나면 `CanLeaveTest`일 때 `LeaveTest`를 호출하고 15초 안에 Edit 모드·Studio 자식 프로세스 0개를 확인합니다. bootstrap 전체 제한은 90초이며, 작업 22·23·F3의 전체 경기 case는 준비 뒤 525초(워밍업 60 + 경기 440 + 여유 25), 정리 15초, 실행부터 정리까지 총 615초를 사용합니다.
- 공유 결과 계약: bootstrap 성공은 위 `FOOD_CHAIN_BOOTSTRAP_OK` 테이블과 정확히 같습니다. 전체 경기 성공은 정확히 `{status="FOOD_CHAIN_STUDIO_CASE_OK",case=<작업별-case>,expectedPlayers=N,serverPlayers=N,readyClients=N,uniqueUserIds=N,projectErrors=0,warmupSeconds=60,lifecycleSeconds=440,scenarioStatus="OK",cleanupStatus="OK"}`입니다. 실패는 같은 `EndTest` 1회 경로로 이름 있는 비성공 테이블을 반환하고, 지표·스크린샷은 결과 형태를 바꾸지 않는 외부 증거로 남깁니다.
- 금지: 계정 자격 증명 요청·처리, MCP가 Studio 파일을 연다고 주장, 운영 장소 생성, 라이브 DataStore 활성화, 게시, 가짜 상품 ID 입력.
- 완료 기준: 일곱 원본·대상 최종 해시가 모두 같고 교체된 기존 바이트는 해시가 같은 백업으로 남으며 `git ls-files --error-unmatch`가 여섯 권위 문서와 상태 문서를 찾습니다. 커밋된 launcher·wrapper·재사용 harness가 존재하고 공식 CLI가 오너 로그인 프로필에서 정확한 로컬 파일과 `$bootstrapSha`를 열며, MCP가 이미 열린 인스턴스에 녹색 연결로 붙어 sentinel과 위의 리터럴 `StudioTestService` 6·8클라이언트 결과가 모두 통과합니다. 각 테스트는 `EndTest` 1회, 외부 제한·필요 시 `LeaveTest`, 15초 내 Edit 모드·자식 프로세스 0개를 증명합니다. 공개된 로그인 사전조건 뒤 오너 개입은 없고 테스트한 커밋 SHA와 clean worktree가 증거에 남습니다. 이후 Studio 게이트도 시작할 때 활성 Studio/MCP 상태를 재검증하며 게시 장소나 온라인 서비스를 전제로 삼지 않습니다.
- QA: 정상 6·8인 실행과 함께 준비 신호 1개 보류, 중복 준비, 추가 플레이어, 프로젝트 오류, 내부 60초·외부 75초 초과를 각각 주입해 이름 있는 실패, `EndTest` 정확히 1회, 필요 시 `LeaveTest`, 15초 내 Edit 모드·자식 프로세스 0개를 확인합니다. 로그아웃 fixture는 자격 증명 접근 없이 `OWNER_STUDIO_REAUTH_REQUIRED`, 허용 목록 밖 파일이 있는 대상은 `HANDOFF_TARGET_DIRTY`를 반환합니다. 오래된 계획 전용 대상은 기존 바이트 백업과 원자 교체를 모두 검증하고, Selene 누락 manifest는 이름 있는 실패를 냅니다.
- 커밋: `chore(toolchain): bootstrap pinned Roblox workspace`

### 작업 2. 소스 구조와 반복 명령 구성

- 구현: 작업 1의 bootstrap·문서를 확장하고 Rojo 프로젝트, 나머지 설정 파일, `scripts/{check,build,qa}.ps1`, 서버·클라이언트 시작점, `src`, `tests`, `assets`, `build` 구조를 만듭니다.
- 금지: 시작 스크립트에 게임 규칙 작성, 순환 서비스 의존성, 생성된 장소 파일을 원본으로 사용.
- 완료 기준: `scripts/check.ps1`, `scripts/build.ps1`이 성공하고 `build/food-chain.rbxlx`가 생성됩니다.
- QA: 중복 Instance 경로가 있는 테스트 프로젝트는 검증기가 거부해야 합니다.
- 커밋: `chore(project): establish Rojo source topology`

### 작업 3. 공용 타입·설정·테스트 러너 정의

- 구현: strict Luau 타입, 라운드·아이템·조합·도구·전투·경제·성능 설정, Remote 계약, 결정론적 RNG, 테이블 기반 테스트 러너를 만듭니다. 타입형 `ProfileStore`·`AtomicUpdateBackend` 포트와 결정론적 `VirtualProfileStore`를 작업 3에서 만들고, 작업 11·16은 이 포트로 트랜잭션을 검증하며 작업 17이 운영형 DataService와 완전 로컬 `UpdateAsync` 호환 백엔드의 동일성 재검증을 소유합니다. 60Hz 공격 틱, 액티브 10종, 유틸리티 5종, 스폰·점수 기준, 최대 95코인 산식, 자격자 최소 30코인, 유료 영향 상한, 로컬 후보 성능·네트워크 예산을 단일 설정에서 관리합니다.
- 금지: `any`, 클라이언트 시간·Instance·테이블 신뢰, 매직 넘버 분산, 실제 외부 ID 기본값.
- 완료 기준: ID와 레시피 참조가 모두 유효하고 액티브 10개·패시브 0개, 60Hz 올림 변환, 최대 보상 95가 검증되며 잘못된 Remote 입력 전체가 서비스 진입 전에 거부됩니다.
- QA: 누락·추가·오류 타입·NaN·무한대·과대·오래된 입력 퍼징을 수행합니다.
- 커밋: `feat(core): define strict game contracts`

### 작업 4. 결정론적 맵과 공간 정보 구성

- 구현: 520x520 수집 맵, 4개 구역, 72개 소켓, 4면 제단, 합법 함정 패드, 지름 240스터드·초기 안전 반지름 120인 전장, 반지름 90의 정확히 12개 스폰 방향과 각 방향의 반지름 40-90 보행 가능 투영 통로, 로비와 전환 구역을 만듭니다.
- 금지: 복사 맵, 런타임 무작위 지형, 이동 불가 지형, 출구·제단 면·필수 경로 위 함정.
- 완료 기준: 각 제단 면으로 최소 한 개의 함정 없는 경로가 있고 12개 스폰 방향, 각 투영 통로, 안전 반지름 66일 때 투영 반지름 58을 포함한 모든 공간 메타데이터가 정확히 맞습니다.
- QA: Studio MCP로 전체 구역 이동과 위·지상 시점 스크린샷을 확인합니다.
- 커밋: `feat(world): create collection and combat arenas`

### 작업 5. UI 기반과 다국어 구조 구성

- 구현: HUD 계층, 모달, 알림, 아이콘 버튼, 안전 영역, 대비·포커스, 글자 크기, 모션 감소, 색상 보조, 한국어·영어 키를 만듭니다.
- 금지: 카드 중첩, 마케팅형 화면, 사용법 설명을 UI에 노출, 컨트롤러에 문구 하드코딩, 글자 겹침.
- 완료 기준: 1920x1080, 1366x768, 휴대폰·태블릿 가로 화면에서 한국어와 영어가 잘리지 않습니다.
- QA: 긴 번역 테스트에서도 줄바꿈과 크기 조절로 겹침이 없어야 합니다.
- 커밋: `feat(ui): establish responsive game interface`

### 작업 6. 3인칭 카메라와 기기별 입력 확정

- 구현: Classic 3인칭, 줌 12-18, FOV 70, 카메라 전방 기준 공격, 70도 근접 공격 범위를 만듭니다.
- 데스크톱: WASD, 마우스, LMB 공격, Shift 대시, Q/E 액티브, F 상호작용, G 1페이즈 장치, R 2페이즈 유틸리티, C 나침반, Tab 가방.
- 게임패드: 스틱, R2 공격, B 대시, LB/RB 액티브, X 상호작용, D-pad Down 장치, Y 유틸리티, D-pad Up 나침반, View 가방.
- 터치: 조이스틱, 카메라 드래그, 공격 72px, 상호작용 64px, 대시·액티브·유틸리티 56px.
- 점프: 1페이즈에서만 허용합니다. 2페이즈에서는 버튼을 숨기고 서버도 거부하지만 중력·경사로·낙하·서버 밀침은 유지합니다.
- 금지: 1인칭, 타깃 고정, 유도 공격, 세 손가락 이상이 필요한 필수 조작, 클라이언트 판정.
- 완료 기준: 물리 버튼 중복 없이 모든 기기에서 동일한 의미의 입력 요청이 발생하고, 2페이즈 점프가 양쪽에서 거부되며, 터치는 최대 두 접점으로 동작합니다.
- 커밋: `feat(input): add third-person cross-device controls`

### 작업 7. 서버 라운드 상태 머신 구현

- 구현: 시간제 라운드 밖 `WAITING_FOR_6 -> Intermission -> Phase1Opening -> Phase1Main -> Phase1Frenzy -> Transition -> Phase2 -> Results` 전역 단계를 서버 시간으로 관리하고, 플레이어 개인 상태와 UI 오버레이를 별도 축으로 둡니다.
- 운영 최소 인원은 6명, Studio 디버그 최소 인원은 1명입니다. 시작 후 명단을 잠그고 늦은 참가자는 다음 판을 기다립니다.
- 금지: 클라이언트 단계 변경, 진행 중인 판에 늦은 참가자 투입, 별도 제작 페이즈 추가.
- 완료 기준: `20/30/150/30/10/180/20`, 총 440초가 가상 시계 테스트와 일치합니다.
- 커밋: `feat(round): add authoritative match lifecycle`

### 작업 8. 공정한 재료 리스폰 구현

- 구현: 활성 재료 수 `clamp(3P+8,26,44)`, 셔플된 타입 가방, 타입별 최소 공급, 10-16초 리스폰, 광란 7-10초, 35초 미수집 재배치, 나침반 20초·10초 갱신을 구현합니다.
- 금지: 클라이언트 소유 픽업, 특정 타입 장기 부재, 고정 지점 반복 리스폰, 미래 위치 공개.
- 완료 기준: 10,000개 시드에서 120초 내 90% 이상 첫 조합, 전환 시 80% 이상 두 조합, RNG 전투력 p90/p10 차이 15% 이하입니다.
- 커밋: `feat(loot): add fair ingredient supply`

### 작업 9. 원자적 인벤토리 구현

- 구현: 6칸 원재료, 첫 빈 칸 획득, 월드 픽업을 예약하지 않는 단일 8초 가방 교체 제안을 구현합니다. 제안은 `pickupId`, `pickupVersion`, 만료 시각, 슬롯별 버전을 담습니다. 확인 때 단계·거리·픽업 상태/버전/만료를 원자 재검증하고, 빈 칸이 생겼으면 선택 슬롯을 보존한 채 첫 빈 칸에 넣으며, 여전히 가득 찼으면 선택 슬롯 버전까지 맞을 때만 교환합니다. 기존 소유자 3초 보호·20초 만료 드롭, 서로 다른 액티브 조합 2칸, 세 번째 제작의 `PendingChoice`, 도구 재고, 순서 번호, nonce, 플레이어별 직렬 트랜잭션을 만듭니다.
- 금지: 패시브 또는 세 번째 조합 슬롯, 조용한 교체, 한 아이템의 두 저장소 동시 존재, 재료 스택, 조합 거래·드롭, 라운드 아이템 영구 저장.
- 완료 기준: 대상 선점·거리 이탈·만료·픽업 버전 변경은 아무것도 파괴하지 않고, 제안 뒤 생긴 빈 칸은 선택 슬롯을 파괴하지 않으며, 가방이 찬 경우 슬롯 버전 불일치는 전체 거부합니다. 중복·순서가 뒤바뀐 요청은 한 번만 처리되고 모든 선택 분기 뒤 조합 2개 이하와 예약·고아 아이템 0개를 보장합니다.
- 커밋: `feat(inventory): add atomic round item state`

### 작업 10. 4면 제단 제작 구현

- 구현: 장착 중복 조합의 채널 전 거절, 2개 재료, 150틱(2.5초) 채널, 3초 면 임대, 입력 예약, 4명 동시 제작, 대기열 없음, 자발 취소 뒤 1.25초 재획득 제한, 합법 취소 시 동일 재료 복원을 구현합니다. P1 로컬 `12420`틱(`207.000`초)부터 신규 제작을 거절하고 마지막 합법 시작 `12419`틱은 정확히 `12569`틱에 끝납니다. 제단 안쪽 캐릭터 충돌을 끄고, 적대 이동으로 한 번 취소되면 8초 안의 다음 제작 1회가 플레이어 강제 이동을 무시합니다. Phase 1 낙하 판정은 사망이 아니라 이동 복구로 처리해 제작을 취소하고 같은 입력을 복원하며 인벤토리·쿨다운을 유지한 채 정확히 1초 뒤 구역 안전 지점으로 보냅니다. 두 슬롯이 가득 찬 제작 성공 후 10초 동안 기존 1번 삭제, 기존 2번 삭제, 새 조합 삭제 중 하나를 선택합니다.
- 금지: 1페이즈 피해에 의한 취소, 성공 전 소모, 삭제 조합의 드롭·재료 환급·코인 전환, 자동 기존 슬롯 삭제, 세 번째 슬롯, 무작위 품질, 원격 제작, 제단 면 대기열.
- 완료 기준: 중복 조합은 임대·채널·예약을 만들지 않고, `12419`틱은 수락·`12569`틱 완료, `12420`틱은 거절됩니다. 액티브 10종과 면 임대·재획득·안티그리프 마감이 정확하며, 낙하 복구는 정확히 1초 뒤 사망·손실·쿨다운 초기화 없이 끝납니다. 성공 시 두 재료가 한 번만 소모되고 각 선택은 조합 하나만 삭제합니다. 시간 초과·전환은 신규만 삭제하지만 접속 종료는 신규 삭제 뒤 기존 두 라운드 조합도 DNF 정리합니다.
- 커밋: `feat(crafting): add transactional altar recipes`

### 작업 11. 1페이즈 함정·도둑질·유료 재고 구현

- 구현: 무료 Vine Snare·Trap Detector·Smoke Pouch와 재고형 Seal Charm·Thief Glove·Decoy Offering·Push Plate의 승인된 효과·쿨다운을 구현하고, 코인 가격을 Seal 45·Thief 60·Decoy 45·Push 45로 설정합니다. 작업 3의 `ProfileStore`와 가상 어댑터로 효과 전에 재고 1개 차감·쿨다운·세션 토큰·경제 seq·pending 연산을 원자 예약하고 같은 seq 효과를 한 번만 만듭니다. Results/DNF 확정과 중단 라운드 복원 의미를 가상 어댑터로 검증하며 로컬 원자 갱신/임대 동일성은 작업 17에서 재검증합니다.
- 제한: 장착 1종, Vine·Decoy·Push가 공유하는 설치 오브젝트 1개, 도구별 쿨다운, 전체 8초 잠금, 성공 시 재고 1개 소모, 감속 30%·2초 이하, 속박 0.75초 이하, 밀치기 8스터드 이하, 도둑질 면역 30초.
- 금지: 피해·사망, 조합·봉인 재료 도둑질, 재료 3개 미만 대상 도둑질, 구매·재접속 쿨다운 초기화.
- 완료 기준: 모든 효과와 대응 수단이 설정값과 일치하고, 예약 전 장애는 변경 0건, 응답 유실 재생은 중복 효과 0건, 정상/이탈 정산은 소비 확정, 라운드 장애는 보상 없이 다음 로드에서 재고·쿨다운 한 번 복원이며, 2페이즈 시작 전에 모두 비활성화됩니다.
- 커밋: `feat(gadgets): add bounded altar competition`

### 작업 12. 서버 판정 수동 전투 구현

- 구현: 하나의 60Hz 고정 틱 코디네이터가 입력 접수, 이동, 피해 전 상태 스냅샷, 같은 틱 피해 묶음, 중단, 사망, 점수 전달을 순서대로 처리합니다. 9/9/14 기본 3연타의 시작 `0/.50/1.05초`, 선딜 `.18/.20/.25초`, 판정 `.10/.10/.12초`, 다음 입력 `.28-.50/.80-1.05초`, 재시작 제한 `.90/1.80/2.70초`를 구현합니다. 사거리 7.5스터드·전방 70도·높이 4.5·시야 안에서 각 타격이 한 명만 선택합니다. 12스터드/0.24초 대시, 첫 0.12초 2페이즈 무적, 0.38초 회복, 6초 쿨다운, 충돌 스윕과 `clamp(RTT/2+50ms,100ms,150ms)` 지연 보정을 구현합니다.
- 금지: 클라이언트가 대상·피해·쿨다운 시간 결정, 유도·고정·처형, 벽·거리 무시.
- 완료 기준: 모든 입력·타격·재시작 틱, 단일 대상 선택 순서, 범위·시야·충돌·무적·쿨다운·지연 현재상태 거부·동시 처치·피해 소유권이 테스트되고 1페이즈 체력 변화는 항상 0입니다.
- 목표 TTK: 기본 공격 완전 적중은 약 8.3초, 동일 수준 실전 빌드는 8-12초.
- 커밋: `feat(combat): add authoritative manual combat`

### 작업 13. 2페이즈 부활·점수·유틸리티 구현

- 구현: 12개 스폰 방향을 매번 반지름 `min(90,현재 안전 반지름-8)`로 투영한 뒤 캐릭터와 6스터드, 모든 적과 32스터드 이상이며 55스터드 안 적 시야가 없는 후보를 거리·마지막 사용·ID 순으로 선택합니다. 조건을 만족하는 곳이 없으면 적 시야 수·거리·사용·ID 순으로 선택하고 보호를 3초에서 5초로 늘립니다. 최종 안전 반지름 66에서는 모든 후보가 검증된 통로의 반지름 58입니다. 초기 배치는 `hash(roundSeed,UserId)`·UserId 순, 같은 틱 부활은 부활 예정 틱·사망 확정 틱·UserId 순으로 한 배치에서 처리합니다. 선택 즉시 앵커를 예약하고 뒤 플레이어는 이를 적 캐릭터로 계산하며, 적과 선행 예약이 0개일 때 최소 거리는 0이 아니라 `+infinity`입니다. 3.5초 부활, 현재 최대 체력 복원, 임시 상태 제거, 빌드·절대 쿨다운 유지, 비충돌 스폰 보호를 구현합니다. 직전 8초 플레이어 유효 피해 `D/T`로 KO `D>=max(20,.25T)`, 도움 `D>=max(20,.20T)`를 계산해 사망당 KO 1명·도움 최대 1명만 인정하고 반복 페어 파밍을 억제합니다.
- 전장은 60초부터 줄어 150초에 55%가 되며 바깥 피해는 보호막을 무시하고 초당 12입니다.
- 금지: 사망 점수 차감, 처치·부활 시 회복·쿨다운 초기화, 유료 유틸리티 성능, 최대 체력 100 하드코딩.
- 완료 기준: `spawn_fallback`의 `spawn_late_shrink`, `initial_spawn_batch`, `simultaneous_respawn_batch` 변형에서 6/8/12명 초기 순서, 같은 틱 예약, 적 0명 `+infinity`, 요청 도착 순서 독립성, 안전 반지름 66의 반지름 58 투영, 일반/대체 스폰 보호 3초/5초, 통로 오류 거부가 통과합니다. 사망 한 번 최대 3점과 처치·도움·동시 사망·환경 사망·반복 파밍·동점 규칙이 결정론적으로 통과하며 부활 후 0-2개 액티브와 각 쿨다운은 유지됩니다.
- 커밋: `feat(match): add respawn score arena`

### 작업 14. 액티브 조합 능력 10종 구현

- 구현: Predator, Serpent, Bulwark, Brute, Raptor, Tracker, Turtle, Scavenger, Stalker, Swift를 승인된 발동·회복·범위·폭·피해 틱·쿨다운·대상 없음·중단·사망 규칙으로 구현합니다. 양의 속도와 감속은 각각 가장 강한 하나만, 보호막은 단일 풀에서 더 큰 값만 교체, 독은 남은 총량이 더 클 때만 교체, 추적 표식은 Cleanse/Smoke로 제거합니다.
- 금지: 패시브 슬롯이나 상시 조합 효과, 1페이즈 능력 발동, 수치 초과, 랜덤 치명타·품질, 정의되지 않은 중첩, 시각 효과를 판정으로 사용.
- 완료 기준: `ability_pipeline`에서 Bulwark/B3, Turtle/Guard, Serpent/Stalker, Cleanse/Smoke, Scavenger, 사망, 경기장 피해의 정확한 체력 추적이 통과하고 어떤 빌드도 두 조합을 초과하지 않습니다.
- 커밋: `feat(abilities): complete combination catalog`

### 작업 15. 전체 HUD와 사용자 흐름 완성

- 구현: 상위 세 축을 `GlobalPhase`, 복합 `PlayerSubstate={Participation,Interaction,CombatLife}`, 동시 최대 1개 `ModalOverlay`로 분리하고 서브상태의 세 구성요소를 각각 검증합니다. `WAITING_FOR_6`, `PROFILE_LOADING`, `PROFILE_UNAVAILABLE`, `INTERMISSION_CANDIDATE`, `NOT_IN_COMBAT`와 상세 한국어 계약의 페이즈별 합법 상태표를 구현합니다. 오버레이 우선순위대로 `PROFILE_STATUS`, `RESULTS`, `NEXT_ROUND_WAIT`, `RESPAWN`, `ACTIVE_REPLACE`, `AFK_WARNING`, `FULL_BAG_OFFER`, `CRAFT_PROGRESS`, `INVENTORY_RECIPE`, `SHOP` 중 하나만 표시하며 프로필 상태는 로딩/재시도 오류와 매치·상점·구매 차단을 보여줍니다. `PHASE_HUD`는 비모달이며 레시피 나침반은 `INVENTORY_RECIPE` 보기입니다. 단계 타이머, 8초 라이브 픽업 가방 교체, 제작 진행·취소·안티그리프, 10초 조합 교체, 0-2개 점유 조합, 도구 재고·쿨다운, 전투 HUD, 점수판, 부활·AFK 경고, 결과, 설정, 다음 판 대기·접속 종료 표시를 완성합니다.
- 금지: 플레이를 가리는 상시 패널, 유료 도구를 승리 보장처럼 표현, 재고·쿨다운·대응 수단 숨김, 서버 지급 전 구매 성공 표시.
- 완료 기준: `scripts/qa.ps1 -Suite topology`가 모든 상태 열거형의 카테시안 곱을 검사해 계약표만 승인하고, 로드 성공·실패·재시도와 실패 중 매치·상점·구매 차단을 검증하며, 불법 조합은 `STATE_COMBINATION_INVALID`로 거부합니다. 모든 정상·오류 상태와 우선순위·시간초과가 데스크톱·게임패드·모바일 UI에 일관되게 표시됩니다.
- 커밋: `feat(ui): complete round and commerce workflows`

### 작업 16. 보상·AFK 방지·획득 경제 구현

- 보상: 완주 15코인, 자연 스폰 재료 최대 10코인, 처음 빈 슬롯에 장착한 조합 2개에 각 5코인, 점수가 인정된 KO 최대 24코인, 1·2·3등 30·20·12코인, 전환 원재료 최대 6코인으로 최대 95입니다. 자연 스폰 재료는 각 서버 자연 스폰 계보의 첫 정상 획득만 세며 교체 드롭 재획득·절도·미끼·같은 계보 재순환은 0입니다. 교체 제작이나 신규 조합 삭제에는 제작 코인을 주지 않습니다.
- 자격: 6-12명 유효 경기, 결과까지 연결, 서버 활동 90초 이상이며 조합 1개와 유효 피해 25 이상 또는 유효 피해 100 이상입니다. 서버 활동은 Phase 1/2의 서버 1초마다 자력 이동 또는 승인된 게임플레이 행동이 하나 이상 있을 때 최대 1초만 더합니다. 강제 이동·카메라만 이동·거절 요청·상점·로딩·대기·리스폰·AFK 정지는 0초입니다. 자격 있는 완주자에게만 최소 30코인을 적용합니다.
- AFK 보호는 2페이즈에만 적용합니다. 44.999초에는 경고 없음, 45.000초에 15초 경고, 60.000초에는 그 틱의 피해·점수보다 먼저 아바타를 무사망 제거합니다. 승인 행동은 타이머를 초기화하고, 정지 뒤 승인 복귀 입력은 정확히 3.5초 부활을 시작합니다.
- 구현: Seal 45·Thief 60·Decoy 45·Push 45코인의 획득 경로와 코스메틱 소비처를 만듭니다. 코인 구매는 작업 3의 `ProfileStore`와 가상 어댑터에서 코인 차감·재고 증가·세션 경제 seq를 원자 확정하며 로컬 `UpdateAsync` 호환 백엔드 동일성은 작업 17에서 재검증합니다.
- 금지: 클라이언트 보고 보상, 재접속·중복 이벤트 보상 반복, 유료 전용 기능, 무작위 보상 판매.
- 완료 기준: `scripts/qa.ps1 -Suite rewards -Seed 7302026`에서 `15+10+10+24+30+6=95`, 초 단위 활동 분류, 자연 스폰 계보 중복 제거, 90초·기여·접속 종료·최소 30 분기, `afk_phase2_clock`, 동시/응답 유실 코인 구매, 중복 없는 결과 정산이 통과하고 Thief도 자격 있는 두 판 이내에 살 수 있습니다.
- 커밋: `feat(economy): add fair rewards and earnable stock`

### 작업 17. 버전형 영구 저장 구현

- 구현: 작업 3의 `ProfileStore`를 주입형 `AtomicUpdateBackend` 위 운영형 `DataService`로 구현합니다. `LocalAtomicUpdateBackend`는 직렬 `UpdateAsync(key,transform)`, 여러 모의 서버 공유 상태, 결정론적 시계, 장애·충돌 주입, snapshot export/import 재시작을 제공합니다. `FoodChainPlayer_v1_{environment}`와 `player:{UserId}` 키에 코인, 승리, 경기, 순위, 도구 재고, `phase1GadgetCooldownExpiresAtByType`, 코스메틱, 설정, 삭제하지 않는 `processedReceiptIds`, 최근 200개 감사 보기, `lastCommittedEconomySeq`, `pendingGadgetOps`, 최근 `roundSettlements`, 세션 임대를 저장하고 작업 11·16 전체 스위트를 다시 실행해 가상 어댑터와 상태·이벤트가 동일해야 합니다.
- 저장: 서버 전용 128비트 `ownerToken`, 주입 UTC 초 시계, 180초 임대, 60초 백엔드 `UpdateAsync` 갱신, `expiresAt<=now` 인수, 이전 토큰 쓰기 거부, 최종 저장 뒤 해제를 구현합니다. 배경 저장은 120초 자동 저장, 종료 저장, 결정론적 1·2·4초 지터 fixture, 마이그레이션, 환경 분리를 사용합니다.
- 금지: 미게시 후보에서 Roblox DataStore 사용, 로컬 백엔드를 cloud 통합 증거로 주장, 클라이언트 저장, 비원자 경쟁 쓰기, 로드 실패 사용자의 경기·구매 허용.
- 완료 기준: 로드는 `PROFILE_LOADING`에서 시작하고 실패 시 `PROFILE_UNAVAILABLE`에서 매치·상점·구매를 차단하며, 재시도 성공은 현재 단계에 따라 후보/다음 판 대기로 갑니다. 가상 시계에서 A가 t=0 획득/180 만료, t=60 갱신/240 만료, B가 t=239 거부/t=240 인수, 이후 A 쓰기 거부를 정확히 통과합니다. 두 서버·snapshot 재시작·마이그레이션·장애·종료·75% 저장 여유와 장치 쿨다운 영속성도 통과하며 Active/유틸리티 쿨다운은 저장하지 않습니다. 실제 cloud DataStore는 명세에 `PendingExternal`로 남습니다.
- 커밋: `feat(data): add versioned player persistence`

### 작업 18. 직접 구매와 중복 없는 영수증 처리

- 구현: 테스트·운영 `ExternalIds`, 오너가 나중에 제공하고 별도 승인할 확정 이름별 재고 묶음, 코스메틱, `ProcessReceipt` 핸들러를 구현합니다. 하나의 프로필 원자 갱신에서 재고와 삭제하지 않는 `processedReceiptIds[PurchaseId]`를 함께 확정합니다. 실제 상품 초기값은 모두 `Enabled=false`, `ExternalProductId=null`이고 묶음 수량과 표시 Robux 가격도 미설정이며 구매 UI와 프롬프트를 숨깁니다. 격리 어댑터에서만 fixture ProductId 1001/1002/1003/1004가 Seal/Thief/Decoy/Push 정확히 1개를 지급하며 MarketplaceService를 호출하지 않습니다.
- 활성 라운드 중 영수증은 영구 재고에 즉시 한 번 반영하지만 현재 라운드의 잠긴 장비와 사용 가능 재고 스냅샷은 바꾸지 않으며 다음 인터미션부터 사용할 수 있습니다.
- 금지: `PromptProductPurchaseFinished`를 지급 증명으로 사용, 랜덤 상품, 재료·조합·2페이즈 성능 판매, 쿨다운 초기화, 가짜 운영 ID.
- 완료 기준: 내구 확정 또는 같은 PurchaseId/ProductId/grantHash 재생만 `PurchaseGranted`입니다. 같은 PurchaseId에 다른 ProductId/hash가 들어오면 프로필·재고·원장 변경 없이 `NotProcessedYet`와 `RECEIPT_ID_CONFLICT`를 반환합니다. 기존 기록 ProductId와 새 ProductId 둘 다 감지 서버에서 즉시 차단되고 환경 전역 `commerce-safety` 원자 레코드로 두 번째 서버와 snapshot 재시작 뒤에도 차단되며 관련 없는 ID는 유지됩니다. 저장 장애·알 수 없는 상품·필수 필드 누락도 정확한 이유와 `NotProcessedYet`입니다. 최근 200개 보기에서 밀려난 영수증까지 한 번만 지급되고, 20,000개 ID/예상 75% 크기에는 프롬프트를 숨기며, 라운드 중 지급은 다음 인터미션에서만 활성화됩니다. 실제 MarketplaceService 연결은 승인된 테스트 장소 단계의 `PendingExternal`입니다.
- 커밋: `feat(monetization): add guaranteed stock purchases`

### 작업 19. 독창적인 시각·음향·출시 표현 완성

- 구현: 4개 구역의 시각 정체성, 제단·전장 랜드마크, 재료·조합·도구 실루엣, 단계 조명, 함정 경고, 타격·점수·제작 피드백, 공간 음향, 아이콘·썸네일을 만듭니다.
- 모든 자산 출처·라이선스·ID를 `assets/manifest.json`에 기록합니다.
- 금지: 판정 가독성을 해치는 효과, 어두운 화면, 출처 없는 무료 모델·음향, 외형에 따른 경고 시간·형태 차이.
- 완료 기준: 낮은 효과 품질, 색상 보조, 모션 감소 상태에서도 필수 경고가 보이고 들립니다.
- 커밋: `feat(presentation): add original game art and feedback`

### 작업 20. 분석과 결정론적 밸런스 기준 구현

- 구현: 단계 이탈, 수집·제작 시간, 조합 선택, 도구 출처·사용·대응, 구매, 전투, 유틸리티, 오류 이벤트를 개인정보 없이 기록합니다. 액티브 45쌍과 유틸리티 5종의 모든 조합을 검사합니다.
- 이름별 장치 4종을 각각 같은 10,000개 시드로 비교합니다. 두 코호트는 `BotPolicy_v1`, 실력, 스폰 RNG, 레시피, 유틸리티, 장착 장치와 해당 장치의 획득 재고 1개가 같고 다른 이름별 재고는 0입니다. 유료 코호트에만 인터미션 tick 0에 구매 재고 1개를 더해 사용 가능 수량 1 대 2를 비교하며, 둘 다 쿨다운/전체 잠금 뒤 첫 결정론적 정책 기회에 같은 방식으로 사용합니다. 장치별·최악값 두 조합 완성률 차이, 활동 60초당 피해, 평균 점수, 승/비승 오즈를 계산하며 분모 0은 통과가 아니라 fixture 오류입니다.
- 금지: 채팅·개인정보·영수증 비밀·과도한 고유값 기록, 공개 수치 변경 없는 숨은 상향.
- 완료 기준: 동일 시드 결과가 동일하고 분모 0 fixture는 거부되며 수집 목표, RNG 격차 15% 이하, TTK 8-12초를 통과합니다. 유료 재고는 두 조합 완성률 +8%p, 60초당 2페이즈 피해 +5%, 평균 점수 +5%, 승/비승 오즈 1.15배를 넘지 않으며, 어떤 액티브 쌍도 중앙값 평균 점수 +10% 또는 3위 내 오즈 1.25배를 넘지 않습니다.
- 커밋: `test(balance): add telemetry and simulation gates`

### 작업 21. 보안·경합·네트워크·저장·영수증 강화

- 구현: 모든 Remote와 트랜잭션에 속도 제한, 순서 검사, 거리·단계·상태 검사, 서버 레이캐스트, 직렬 큐, 종료 정리, 퍼징, 중복·순서 변경·지연 주입을 적용합니다. 60초 워밍업 뒤 12인 30분 합성 부하와 로컬 원자 백엔드·영수증 장애를 함께 검사합니다.
- 하드 예산: 서버 프레임 p95/p99 `16.7/33.3ms` 이하, 전투 backlog 2틱 이하, Lua/전체 메모리 증가 `16/64MiB` 이하, Results 10초 뒤 라운드 Instance 수 warm baseline+2% 이하, 플레이어별 Remote inbound/outbound p95 `8/24KiB/s` 이하, 1초 합계 `64KiB/s` 이하입니다. 대칭 50/150ms 단방향 지연에서 권위 응답 p95는 `180/380ms` 이하이고 150ms 상태 수렴 p99는 `700ms` 이하이며, 각 지표는 워밍업 뒤 표본 1,000개 이상이어야 합니다.
- 금지: 정상 터치·게임패드 입력 차단, 내부 오류·비밀 노출, 잘못된 패킷 한 번으로 강제 퇴장, 손실·중복을 보상으로 숨김.
- 완료 기준: 비정상 입력으로 서버 오류나 권한 없는 상태 변경이 0건이고 모든 프레임·backlog·메모리·정리·Remote·응답·수렴 예산이 표본 수와 함께 통과해야 합니다. 초과, NaN, 분모 0, 표본 누락, 단계 교착은 이름 있는 실패입니다.
- 커밋: `test(security): harden authoritative boundaries`

### 작업 22. Roblox Studio MCP 전체 사전 QA

- 구현: 작업 22 구현을 먼저 커밋해 `$task22Sha=git rev-parse HEAD`를 확정하고 clean worktree에서 그 SHA만 검사합니다. Studio가 필요 없는 전체 unit/integration 테스트와 `combat_trade_rewind`, `transition_atomic`, `ability_pipeline`, `spawn_fallback`, `score_ledger`의 정확한 이벤트 추적을 먼저 통과시킵니다. 이어 `scripts/open-studio.ps1 -Place (Resolve-Path build/food-chain.rbxlx) -Commit $task22Sha -Lane task-22`로 정확한 빌드와 SHA의 Edit 세션을 열고 MCP를 그 활성 세션에 붙입니다. 그 세션에서 6클라이언트 완전한 한 판, 8클라이언트 부하 한 판, 모든 기기·지연·재접속·늦은 참가·도구·조합·능력·유틸리티·로컬 저장·영수증·언어·접근성을 검사합니다. 모든 N=6/8 엔진 실행은 작업 1의 공유 runner를 변경 없이 호출합니다. 준비 단계만 내부 60초·watchdog 75초를 쓰고, 준비 뒤에는 워밍업 60초·경기 440초·여유 25초의 시나리오 제한 525초, 정리 15초, 전체 615초를 적용합니다. case 종료 때 `EndTest`를 정확히 한 번 호출하고 어느 제한이나 오류에서도 필요 시 `LeaveTest` 뒤 Edit 모드·자식 프로세스 0개를 확인합니다. 서버 프레임·backlog·Remote·응답·수렴·정리 예산과 함께 데스크톱/게임패드 client p95 `25ms`, 휴대폰/태블릿 p95 `33.3ms`, 모든 기기 p99 `50ms` 이하를 강제합니다. 추적 파일 수정이 생기면 새 작업 22 커밋을 만들고 새 SHA에서 작업 22 QA 전체를 다시 시작합니다.
- 금지: 코드만 읽고 통과 처리, 프로젝트 오류 숨김, 합성 12인 테스트로 6·8인 실제 세션 대체, 실제 기기·실구매 검증을 완료했다고 주장.
- 완료 기준: 승인된 상세 게임 계약의 정확한 fixture로 다섯 결정론적 추적과 Studio 외 자동화가 실행 전에 통과하고, 공유 판정기의 정확한 N=6/8 리터럴 결과와 정리 증거를 남기며, 결과 화면까지 오류·아이템 중복·고립 플레이어·잘못된 점수 없이 도달합니다. 모든 서버·클라이언트·메모리·Remote·응답·수렴·정리 예산이 필요한 표본 수와 함께 통과합니다. 실제 기기·실구매·12명 비공개 베타·cloud 서비스 연결만 후속으로 남습니다.
- QA: launcher가 절대 빌드 경로·기대 SHA·Studio ID를 기록한 뒤 MCP가 붙어야 합니다. 다른 SHA의 복사 빌드를 열면 MCP 동작 전에 거부하고 이름 있는 실패 증거를 남깁니다.
- 커밋: `test(studio): complete multiplayer pre-QA`

### 작업 23. 미게시 출시 후보·게시 방지·사용자 QA 인계

- 구현: 출시 문서·스크립트, 비활성 상거래 설정, 게시 사전검사·롤백, 사용자 QA 체크리스트 schema를 먼저 커밋하고 `rcSha=git rev-parse HEAD`를 확정한 뒤 그 후보에서는 소스와 문서를 더 수정하지 않습니다. 하나의 깨끗한 detached `rcSha` worktree에서 `build/food-chain.rbxlx`를 만들고 `scripts/qa.ps1 -Suite release-replay -Commit $rcSha -Todos 1-23 -Phase premanifest -PositiveAndNegative -OutputDir <attemptDir>/task-23/premanifest`를 실행합니다. premanifest가 통과하면 `studioCandidate=<attemptDir>/task-23/studio-candidate`를 정의하고 그 정확한 빌드를 `studioCandidate/food-chain.rbxlx`로 복사해 build hash와 `rcSha`를 기록·검증한 뒤 읽기 전용으로 만듭니다. 이 manifest 이전 Studio 입력은 `<frozenCandidate>`가 아닙니다. `scripts/open-studio.ps1 -Place <studioCandidate>/food-chain.rbxlx -Commit $rcSha -Lane task-23`으로 열고 MCP를 그 활성 세션에 붙인 뒤 `scripts/qa.ps1 -Suite studio-catalog -Commit $rcSha -Players 6,8 -Devices desktop,gamepad,phone,tablet -Latency 50,150 -OutputDir <attemptDir>/task-23/studio`를 실행합니다. 각 N=6/8 catalog case는 작업 1 공유 runner를 사용하며 준비 60/75초, 준비 뒤 시나리오 525초, 정리 15초, 전체 615초, 종료 시 `EndTest` 1회, 제한·오류 시 필요하면 `LeaveTest`, Edit 모드·자식 프로세스 0개 계약을 강제합니다. 작업 23의 premanifest 항목은 manifest를 읽지 않고 빌드 재현·스모크, 비활성 상거래 형태, 게시 거부, 롤백, 체크리스트 schema를 검사합니다. 모든 premanifest·Studio 증거가 닫힌 뒤 마지막으로 `build/release-manifest.json`을 한 번 생성합니다. manifest는 정확한 `rcSha`, 소스·설정·빌드, premanifest·Studio 증거 해시만 포함하고 자기 자신, 이후 검증 attestation, F1-F4 출력은 해시 영역에서 제외합니다. 그 다음에만 이미 검증한 build와 새 manifest를 하나의 불변 묶음으로 복사·해시 검증해 `<frozenCandidate>`를 정의합니다. `scripts/verify-release.ps1 -ReadOnly -Commit $rcSha -Manifest <frozenCandidate>/release-manifest.json -OutputDir <attemptDir>/task-23/verify`를 실행하며 검증기는 후보를 바꾸거나 증거·manifest를 다시 만들 수 없습니다. 명세에는 `placeId=null`, `placeVersion=null`, `commerceEnabled=false`, 모든 외부 상품 `false/null/null/null`, cloud DataStore/Marketplace `PendingExternal`을 기록합니다.
- 사용자 체크리스트: 실제 12명 비공개 베타, 실제 기기, 실제 계정 구매, 재미·타격감·밸런스, cloud 통합, 운영 승인의 항목·담당·증거 칸이 모두 존재하고 상태는 `PendingExternal`이어야 합니다. 실제 결과는 작업 23과 F1-F4를 막지 않습니다.
- 금지: 운영 공개, 라이브 ID·DataStore 활성화, 사용자 승인 없는 대시보드 상품 생성, 봇 결과만으로 수익·밸런스 성공 선언.
- 완료 기준: 깨끗한 `rcSha` 체크아웃에서 빌드가 재현되고 premanifest replay가 정상 23/23·실패 23/23이며, hash-bound 읽기 전용 `studioCandidate`가 premanifest 뒤·Studio 실행 전에만 생성됩니다. 작업 22 전체 카탈로그는 공유 N=6/8 판정기로 같은 SHA에서 재생성됩니다. 모든 정상·실패 증거 헤더는 `rcSha`를 기록하고, 증거 뒤 생성된 manifest는 선언된 비순환 영역만 해시하며 `<frozenCandidate>`는 manifest 뒤에만 생성되고 읽기 전용 검증이 모두 확인합니다. 로컬 `.rbxlx` 스모크, 비활성 상거래 명세, 입력 누락 게시 거부, 롤백 dry-run, 체크리스트 artifact 구조·완전성은 통과하되 실제 사람·cloud 항목은 `PendingExternal`이어야 합니다. 소스 수정이 생기면 새 `rcSha`로 build·premanifest·`studioCandidate`·카탈로그·manifest·`<frozenCandidate>`·검증을 모두 처음부터 다시 합니다.
- QA: 정상 경로는 build -> premanifest -> `studioCandidate` 생성·해시 고정 -> CLI 실행 -> MCP 연결 -> 공유 판정기 Studio 카탈로그 -> manifest -> `<frozenCandidate>` 생성·해시 고정 -> 읽기 전용 검증 순서를 지킵니다. manifest 전에 `<frozenCandidate>`를 사용하거나 활성 Studio 파일·SHA가 다르거나 공유 판정기 정리가 실패하면 MCP 연결 또는 다음 단계 전에 거부합니다.
- 커밋: `docs(release): package unpublished QA handoff`

## 최종 검증 F1-F4

모든 작업이 끝난 뒤 `scripts/prepare-final-lanes.ps1 -Commit $rcSha -Candidate <frozenCandidate> -Lanes F1,F2,F3,F4`가 네 개의 별도 clean detached worktree를 만들고 이미 생성된 build/manifest를 각각 복사·해시 검증·읽기 전용 처리합니다. 각 lane은 `<attemptDir>/F1`부터 `/F4`까지 독립 출력만 쓰며 빌드·manifest 재생성, 후보 수정, 공유 증거 쓰기를 할 수 없습니다. 그 뒤 네 검증을 병렬 실행하고 모두 승인하면 사람 체크리스트 결과를 기다리지 않고 기술 완료입니다.

### F1. 계획 준수

- F1 lane의 독립 검토자가 읽기 전용 복사 manifest에서 `rcSha`를 읽고 `scripts/qa.ps1 -Suite final-compliance -Commit $rcSha -Plan .omo/plans/roblox-food-chain.md -Manifest <laneCandidate>/release-manifest.json -OutputDir <attemptDir>/F1`을 실행해 필수/금지 범위와 23개 기준을 작업 23의 최종 SHA 증거에 100% 연결하고 `F1-plan-compliance.json`을 만듭니다. 모든 정상·실패 헤더는 같은 SHA를 기록합니다.
- lane-local fixture에서 작업 16 증거를 뺀 복사본은 반드시 `F1-plan-compliance-failure.txt`를 만들며, 누락·오래된 SHA·자기 보고만 있는 증거·모순·후보 수정·공유 쓰기는 거부합니다.

### F2. 코드 품질

- F2 lane의 독립 검토자가 `scripts/check.ps1`과 `scripts/qa.ps1 -Suite final-quality -Commit $rcSha -OutputDir <attemptDir>/F2`로 후보를 다시 빌드하지 않은 채 build hash, 포맷, Selene, sourcemap, 전체 테스트, 보안, 영수증, 저장, strict 타입, 책임·정리와 모든 성능·네트워크 예산의 초과 실패 fixture를 검사해 `F2-code-quality.zip`을 만들고 모든 정상·실패 헤더에 같은 SHA를 기록합니다.
- `KnownDiagnostic` 또는 어느 초과 예산 fixture라도 이름 있는 비정상 종료와 `<attemptDir>/F2/F2-code-quality-failure.txt`를 만들지 않거나 프로젝트 진단·비게이트 예산이 하나라도 있으면 거부합니다.

### F3. 실제 Studio 수동 QA

- F3 lane에서 Codex가 먼저 `scripts/open-studio.ps1 -Place <laneCandidate>/food-chain.rbxlx -Commit $rcSha -Lane F3`로 lane 후보를 열고, 활성 파일·SHA·lane이 모두 맞을 때만 MCP를 붙입니다. 그 다음 `scripts/qa.ps1 -Suite final-studio -Commit $rcSha -Catalog full -Players 6,8 -Devices desktop,gamepad,phone,tablet -Latency 50,150 -OutputDir <attemptDir>/F3`으로 작업 22의 정상·실패 전체 카탈로그를 독립 재생합니다. 모든 N=6/8 실행은 작업 1 공유 runner의 준비 60/75초, 준비 뒤 시나리오 525초, 정리 15초, 전체 615초를 적용하고, N명 Players·N개 고유 준비 신호·추가/중복/프로젝트 오류 0건·종료 시 `EndTest` 1회·필요 시 `LeaveTest`·Edit 모드·자식 프로세스 0개를 그대로 검사합니다. 다섯 추적, 모든 장치·레시피·능력·유틸리티, 저장·영수증, 재접속·늦은 참가, 한국어·영어·접근성, 핵심 실패 주입을 빠짐없이 포함합니다.
- 모든 서버·클라이언트·메모리·Remote·응답·수렴·정리 예산과 표본 수를 실제 세션에서 검사하고 결과·콘솔·상태 추적·지표·스크린샷을 `<attemptDir>/F3/F3-studio-manual.zip`과 실패 주입 `<attemptDir>/F3/F3-studio-manual-failure.zip`로 남깁니다. 누락·표본 부족·초과·코드 검토·합성 테스트만 있는 증거는 거부합니다.
- 다른 활성 파일·SHA·lane 또는 공유 판정기·정리 불일치 fixture는 MCP 동작이나 다음 case 전에 이름 있는 실패로 거부합니다.

### F4. 범위 일치

- F4 lane의 독립 검토자가 `scripts/qa.ps1 -Suite final-scope -Commit $rcSha -Plan .omo/plans/roblox-food-chain.md -Manifest <laneCandidate>/release-manifest.json -OutputDir <attemptDir>/F4`로 2페이즈 계약, 공개·제한된 유료 1페이즈 간접 이점, 금지 범위를 검사해 `F4-scope-fidelity.json`을 만들고 모든 정상·실패 헤더에 같은 SHA를 기록합니다.
- lane-local `PaidPhase2DamageSku` fixture가 실패해 `F4-scope-fidelity-failure.txt`를 만들지 않거나 직접 2페이즈 유료 전투력·랜덤 수익화·복제 자산·미승인 외부 작업·후보 수정·공유 쓰기가 있으면 거부합니다.

## 커밋 전략

- 작업 2-21은 대상 QA를 통과한 뒤 작업별 커밋을 만듭니다.
- SHA 고정이 필요한 작업 1과 22는 구현을 먼저 커밋하고 clean worktree에서 그 SHA의 전체 작업 QA를 실행합니다. 수정이 생기면 새 커밋에서 전체 gate를 다시 시작합니다.
- 작업 23은 최종 후보를 먼저 커밋해 `rcSha`를 정한 뒤 clean checkout에서 build, premanifest, Studio catalog, manifest, 읽기 전용 검증을 순서대로 다시 실행합니다.

## 성공 조건

- 새 체크아웃에서 고정 도구 설치, 정적 검사, Rojo 빌드, Studio 테스트를 문서대로 재현할 수 있습니다.
- 6-12명이 총 440초의 두 단계 라운드를 완주할 수 있습니다.
- 1페이즈 수집·제작·비피해 경쟁이 원자적이고 중복이나 조용한 손실이 없습니다.
- 유료 1페이즈 재고는 더 좋은 조합 확보에 도움을 줄 수 있지만 무료 획득 가능, 공개, 재고 소모, 쿨다운, 대응 가능 조건을 모두 만족합니다.
- 2페이즈는 정확히 두 액티브 슬롯에 0-2개 조합을 장착하며 부족분을 자동 지급하지 않고, 패시브 없는 안정적인 3인칭 수동 전투, 정확한 최대 체력 부활, 점수·동점 규칙, 무료 공용 유틸리티를 제공합니다.
- 기본 공격 완전 적중 TTK는 약 8.3초이고 동시 확정 공격은 결정적으로 교환되며, 사망당 KO 1명·도움 최대 1명, 경기당 최대 보상 95코인을 지킵니다.
- 비정상 Remote, 지연, 접속 종료, 전환, 로컬 원자 백엔드 장애, 중복 영수증에서 권한 없는 변경, 중복, 조용한 손실, 중복 지급이 없습니다.
- 한국어·영어 UI가 데스크톱, 게임패드, 휴대폰, 태블릿에서 겹치지 않고 모든 정상·오류 상태를 표시합니다.
- 미게시 로컬 출시 후보, 비활성 상거래 명세, 게시·롤백 방지, 사용자 QA 문서가 준비됩니다. 테스트 장소 게시와 실제 상품은 오너가 장소·권한·ID·수량·가격을 별도 승인하기 전까지 진행하지 않습니다.
