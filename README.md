# Food Chain

![Roblox Studio 전투 화면](docs/assets/studio-arena.jpg)

이전 Studio 검수 화면입니다. 점수와 타이머는 미리보기 값이며 최신 빌드의 전체 경기 검증은 남아 있습니다.

재료를 모아 전투 능력을 만들고, 짧은 개인전에서 점수를 겨루는 Roblox 게임입니다. 수집 경로 선택이 전투 스타일로 이어지는 게임을 만들기 위해 시작했습니다.

## 개발 및 실행

Roblox Studio와 Luau를 사용하며 Rojo 프로젝트 설정은 `default.project.json`에서 확인할 수 있습니다. 저장소의 PowerShell 환경에서 `scripts/check.ps1`과 `scripts/build.ps1`을 실행하고 `build/food-chain.rbxlx`를 Studio에서 엽니다.

Codex는 기존 코드 탐색, 단계별 구현, 검수 시나리오 정리와 결과 대조에 활용했습니다.

- [개발 이력](docs/DEVELOPMENT_HISTORY.md)
- [시스템 구조](docs/ARCHITECTURE.md)
- [게임 시스템](docs/GAME_SYSTEMS.md)
- [테스트와 검수](docs/TESTING.md)
- [향후 개발 계획](docs/ROADMAP.md)

## 개발 현황

로컬 개발 후보에는 재료 수집, 제단 제작, 전투 능력 10종과 점수 규칙이 구현돼 있습니다. 실시간 HUD, 일반 플레이의 제작 흐름 및 보상 정산 연결은 추가 검증이 필요합니다. 실제 클라우드 저장과 결제는 테스트 범위 밖입니다.
