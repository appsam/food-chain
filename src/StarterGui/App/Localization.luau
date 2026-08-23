--!strict

type Catalog = { [string]: string }
type Diagnostic = { ok: boolean, code: string, locale: string, key: string }
type Coverage = {
	ok: boolean,
	visibleKeyCount: number,
	localeCounts: { [string]: number },
	missing: { string },
}

local English: Catalog = {
	["app.name"] = "FOOD CHAIN",
	["phase.collect"] = "COLLECT",
	["phase.battle"] = "BATTLE",
	["phase.results"] = "RESULTS",
	["phase.nextRound"] = "NEXT ROUND",
	["phase.timeLeft"] = "TIME LEFT",
	["phase.opening"] = "OPENING",
	["phase.normal"] = "NORMAL",
	["phase.frenzy"] = "FRENZY",
	["phase.main"] = "MAIN",
	["phase.arena"] = "ARENA",
	["phase.waiting"] = "WAITING FOR PLAYERS",
	["phase.intermission"] = "INTERMISSION",
	["status.ready"] = "READY",
	["status.safe"] = "SAFE",
	["status.contested"] = "CONTESTED",
	["status.waiting"] = "WAITING",
	["status.loading"] = "LOADING",
	["status.retry"] = "RETRY AVAILABLE",
	["status.respawn"] = "RESPAWNING",
	["status.afk"] = "AFK SUSPENDED",
	["status.blocked"] = "BLOCKED",
	["status.disabled"] = "EMPTY",
	["status.equipped"] = "EQUIPPED",
	["status.available"] = "AVAILABLE",
	["hud.health"] = "HEALTH",
	["hud.score"] = "SCORE",
	["hud.ingredients"] = "INGREDIENTS",
	["hud.active"] = "ACTIVE",
	["hud.inventory"] = "RECIPES",
	["hud.team"] = "TEAM",
	["hud.objective"] = "OBJECTIVE",
	["hud.gadget"] = "GADGET STOCK",
	["hud.utility"] = "UTILITY",
	["hud.cooldown"] = "COOLDOWN",
	["hud.respawn"] = "RETURN TIMER",
	["hud.afk"] = "AFK WARNING",
	["hud.result"] = "ROUND SUMMARY",
	["ingredient.tideKelp"] = "TIDE KELP",
	["ingredient.sunPepper"] = "SUN PEPPER",
	["ingredient.mossCap"] = "MOSS CAP",
	["ingredient.emberSalt"] = "EMBER SALT",
	["ingredient.crispRoot"] = "CRISP ROOT",
	["ingredient.cloudBerry"] = "CLOUD BERRY",
	["recipe.tidalRush"] = "TIDAL RUSH",
	["recipe.emberGuard"] = "EMBER GUARD",
	["recipe.mossStep"] = "MOSS STEP",
	["recipe.slotEmpty"] = "EMPTY ACTIVE",
	["gadget.seal"] = "SEAL",
	["utility.cleanse"] = "CLEANSE",
	["utility.free"] = "FREE UTILITY",
	["objective.collect"] = "Collect ingredients and reach the altar.",
	["objective.survive"] = "Stay alive and outscore the arena.",
	["objective.waiting"] = "Waiting for the next eligible round.",
	["objective.choose"] = "Choose a gadget + utility.",
	["objective.craft"] = "Channel the altar without losing your inputs.",
	["objective.results"] = "Review placement and confirmed rewards.",
	["control.attack"] = "ATTACK",
	["control.dash"] = "DASH",
	["control.interact"] = "USE",
	["control.gadget"] = "GADGET",
	["control.utility"] = "UTILITY",
	["control.activeOne"] = "ACTIVE 1",
	["control.activeTwo"] = "ACTIVE 2",
	["control.inventory"] = "RECIPES",
	["control.compass"] = "COMPASS",
	["control.settings"] = "SETTINGS",
	["control.cancel"] = "CANCEL",
	["control.retry"] = "RETRY",
	["control.shop"] = "SHOP",
	["tooltip.attack"] = "Basic attack",
	["tooltip.dash"] = "Quick movement burst",
	["tooltip.interact"] = "Use nearby object",
	["tooltip.gadget"] = "Phase 1 collection gadget",
	["tooltip.utility"] = "Phase 2 combat utility",
	["tooltip.activeOne"] = "Use first equipped recipe",
	["tooltip.activeTwo"] = "Use second equipped recipe",
	["tooltip.inventory"] = "Open ingredients and recipes",
	["tooltip.compass"] = "Open compass",
	["tooltip.settings"] = "Open accessibility settings",
	["tooltip.cancel"] = "Cancel the current interaction",
	["tooltip.retry"] = "Retry profile loading",
	["tooltip.shop"] = "Open the intermission shop",
	["modal.close"] = "CLOSE",
	["modal.cancel"] = "CANCEL",
	["modal.confirm"] = "CONFIRM",
	["modal.recipe.title"] = "INGREDIENTS & RECIPES",
	["modal.recipe.subtitle"] = "Combine collected ingredients into match-ready recipes.",
	["modal.recipe.rawTab"] = "RAW",
	["modal.recipe.recipeTab"] = "RECIPES",
	["modal.recipe.known"] = "KNOWN RECIPES",
	["modal.recipe.requirement"] = "REQUIRES",
	["modal.recipe.ready"] = "READY TO EQUIP",
	["modal.replace.title"] = "CHOOSE AN ACTIVE SLOT",
	["modal.replace.body"] = "Both Active slots are occupied. Replace one recipe or safely discard the new recipe.",
	["modal.replace.new"] = "NEW RECIPE",
	["modal.replace.discard"] = "DISCARD NEW",
	["modal.settings.title"] = "ACCESSIBILITY",
	["modal.settings.subtitle"] = "Interface preferences apply immediately.",
	["settings.reducedMotion"] = "REDUCED MOTION",
	["settings.reducedMotion.body"] = "Removes non-essential interface movement.",
	["settings.colorAssist"] = "COLOR ASSIST",
	["settings.colorAssist.body"] = "Adds text markers to semantic color states.",
	["settings.textScale"] = "TEXT SIZE",
	["settings.textScale.body"] = "Adjusts labels without moving controls.",
	["settings.off"] = "OFF",
	["settings.on"] = "ON",
	["settings.textSmall"] = "SMALL",
	["settings.textDefault"] = "DEFAULT",
	["settings.textLarge"] = "LARGE",
	["toast.error.generic"] = "Action unavailable. Try again.",
	["toast.inventory.full"] = "Ingredient bag is full.",
	["toast.recipe.ready"] = "Recipe ready to equip.",
	["notification.longTest"] = "Choose an equipped recipe to replace, or safely discard the new recipe.",
	["overlay.profile.title"] = "PROFILE STATUS",
	["overlay.results.title"] = "ROUND RESULTS",
	["overlay.nextRound.title"] = "NEXT ROUND WAIT",
	["overlay.respawn.title"] = "RETURNING TO PLAY",
	["overlay.profile.loading"] = "Loading your profile. Match, shop, and purchase actions are unavailable until it completes.",
	["overlay.profile.retry"] = "Profile loading failed. Retry to join a future round; no purchase or match action is available while unavailable.",
	["overlay.results.body"] = "Placement and rewards are server-confirmed. Round-only inventory is now cleared.",
	["overlay.nextRound.body"] = "You are safe in the lobby. The next intermission will offer a new roster candidate window.",
	["overlay.respawn.body"] = "Return input becomes available after the server respawn deadline.",
	["overlay.afk.title"] = "AFK WARNING",
	["overlay.afk.body"] = "Meaningful input resets this warning. Suspension starts at the server deadline.",
	["overlay.bag.title"] = "BAG FULL",
	["overlay.bag.body"] = "Choose a live replacement offer before its eight-second window expires.",
	["overlay.bag.expiry"] = "8s · movement and dash remain available",
	["overlay.craft.title"] = "ALTAR CHANNEL",
	["overlay.craft.body"] = "The server owns the two-and-a-half-second channel. Movement and cancellation rules are shown here.",
	["overlay.shop.title"] = "INTERMISSION SHOP",
	["overlay.shop.body"] = "Earned stock and cosmetics are shown with their confirmed prices. Disabled products stay hidden.",
	["profile.loading"] = "PROFILE LOADING",
	["profile.retry"] = "PROFILE UNAVAILABLE · RETRY",
	["result.confirmed"] = "SERVER CONFIRMED",
	["status.cooldownReady"] = "READY",
	["status.phaseLocked"] = "PHASE LOCKED",
	["copy.unavailable"] = "Content unavailable",
}

local Korean: Catalog = {
	["app.name"] = "푸드 체인",
	["phase.collect"] = "수집",
	["phase.battle"] = "전투",
	["phase.results"] = "결과",
	["phase.nextRound"] = "다음 라운드",
	["phase.timeLeft"] = "남은 시간",
	["phase.opening"] = "초반",
	["phase.normal"] = "일반",
	["phase.frenzy"] = "광란",
	["phase.main"] = "메인",
	["phase.arena"] = "아레나",
	["phase.waiting"] = "플레이어 대기",
	["phase.intermission"] = "인터미션",
	["status.ready"] = "준비",
	["status.safe"] = "안전",
	["status.contested"] = "경합 중",
	["status.waiting"] = "대기 중",
	["status.loading"] = "불러오는 중",
	["status.retry"] = "재시도 가능",
	["status.respawn"] = "리스폰 중",
	["status.afk"] = "자리 비움 정지",
	["status.blocked"] = "차단됨",
	["status.disabled"] = "비어 있음",
	["status.equipped"] = "장착됨",
	["status.available"] = "사용 가능",
	["hud.health"] = "체력",
	["hud.score"] = "점수",
	["hud.ingredients"] = "재료",
	["hud.active"] = "액티브",
	["hud.inventory"] = "조합식",
	["hud.team"] = "팀",
	["hud.objective"] = "목표",
	["hud.gadget"] = "도구 재고",
	["hud.utility"] = "유틸리티",
	["hud.cooldown"] = "쿨다운",
	["hud.respawn"] = "복귀 시간",
	["hud.afk"] = "자리 비움 경고",
	["hud.result"] = "라운드 요약",
	["ingredient.tideKelp"] = "파도 다시마",
	["ingredient.sunPepper"] = "태양 고추",
	["ingredient.mossCap"] = "이끼 버섯",
	["ingredient.emberSalt"] = "불씨 소금",
	["ingredient.crispRoot"] = "바삭 뿌리",
	["ingredient.cloudBerry"] = "구름 열매",
	["recipe.tidalRush"] = "밀물 돌진",
	["recipe.emberGuard"] = "불씨 방어",
	["recipe.mossStep"] = "이끼 걸음",
	["recipe.slotEmpty"] = "빈 액티브",
	["gadget.seal"] = "봉인",
	["utility.cleanse"] = "정화",
	["utility.free"] = "무료 유틸리티",
	["objective.collect"] = "재료를 모아 제단으로 이동하세요.",
	["objective.survive"] = "살아남아 아레나에서 앞서세요.",
	["objective.waiting"] = "다음 참가 가능한 라운드를 기다리는 중입니다.",
	["objective.choose"] = "도구 + 유틸리티를 선택하세요.",
	["objective.craft"] = "재료를 잃지 않고 제단 채널을 완료하세요.",
	["objective.results"] = "순위와 확정 보상을 확인하세요.",
	["control.attack"] = "공격",
	["control.dash"] = "회피",
	["control.interact"] = "사용",
	["control.gadget"] = "도구",
	["control.utility"] = "유틸리티",
	["control.activeOne"] = "액티브 1",
	["control.activeTwo"] = "액티브 2",
	["control.inventory"] = "조합식",
	["control.compass"] = "나침반",
	["control.settings"] = "설정",
	["control.cancel"] = "취소",
	["control.retry"] = "재시도",
	["control.shop"] = "상점",
	["tooltip.attack"] = "기본 공격",
	["tooltip.dash"] = "빠르게 이동합니다",
	["tooltip.interact"] = "가까운 대상을 사용합니다",
	["tooltip.gadget"] = "1단계 수집 도구",
	["tooltip.utility"] = "2단계 전투 유틸리티",
	["tooltip.activeOne"] = "첫 번째 장착 조합 사용",
	["tooltip.activeTwo"] = "두 번째 장착 조합 사용",
	["tooltip.inventory"] = "재료와 조합식 열기",
	["tooltip.compass"] = "나침반 열기",
	["tooltip.settings"] = "접근성 설정 열기",
	["tooltip.cancel"] = "현재 상호작용 취소",
	["tooltip.retry"] = "프로필 불러오기 재시도",
	["tooltip.shop"] = "인터미션 상점 열기",
	["modal.close"] = "닫기",
	["modal.cancel"] = "취소",
	["modal.confirm"] = "확인",
	["modal.recipe.title"] = "재료 및 조합식",
	["modal.recipe.subtitle"] = "수집한 재료를 이번 경기에서 사용할 조합으로 만드세요.",
	["modal.recipe.rawTab"] = "재료",
	["modal.recipe.recipeTab"] = "조합식",
	["modal.recipe.known"] = "확인한 조합식",
	["modal.recipe.requirement"] = "필요 재료",
	["modal.recipe.ready"] = "장착 가능",
	["modal.replace.title"] = "액티브 슬롯 선택",
	["modal.replace.body"] = "액티브 슬롯이 모두 찼습니다. 기존 조합 하나를 교체하거나 새 조합을 안전하게 폐기하세요.",
	["modal.replace.new"] = "새 조합",
	["modal.replace.discard"] = "새 조합 폐기",
	["modal.settings.title"] = "접근성",
	["modal.settings.subtitle"] = "인터페이스 설정이 즉시 적용됩니다.",
	["settings.reducedMotion"] = "동작 줄이기",
	["settings.reducedMotion.body"] = "불필요한 인터페이스 움직임을 제거합니다.",
	["settings.colorAssist"] = "색상 보조",
	["settings.colorAssist.body"] = "의미 색상에 텍스트 표시를 추가합니다.",
	["settings.textScale"] = "글자 크기",
	["settings.textScale.body"] = "조작 버튼 위치를 유지하며 글자를 조절합니다.",
	["settings.off"] = "끔",
	["settings.on"] = "켬",
	["settings.textSmall"] = "작게",
	["settings.textDefault"] = "기본",
	["settings.textLarge"] = "크게",
	["toast.error.generic"] = "지금은 사용할 수 없습니다. 다시 시도하세요.",
	["toast.inventory.full"] = "재료 가방이 가득 찼습니다.",
	["toast.recipe.ready"] = "조합을 액티브 슬롯에 장착할 수 있습니다.",
	["notification.longTest"] = "획득한 조합을 액티브 슬롯에 장착하려면 기존 조합 하나를 선택하거나 새 조합을 안전하게 폐기하세요",
	["overlay.profile.title"] = "프로필 상태",
	["overlay.results.title"] = "라운드 결과",
	["overlay.nextRound.title"] = "다음 라운드 대기",
	["overlay.respawn.title"] = "경기로 복귀 중",
	["overlay.profile.loading"] = "프로필을 불러오는 중입니다. 완료될 때까지 매치·상점·구매를 사용할 수 없습니다.",
	["overlay.profile.retry"] = "프로필을 불러오지 못했습니다. 재시도해 다음 라운드에 참가할 수 있습니다.",
	["overlay.results.body"] = "순위와 보상은 서버가 확정했습니다. 라운드 전용 아이템을 정리했습니다.",
	["overlay.nextRound.body"] = "로비에서 안전하게 대기합니다. 다음 인터미션에 새 참가 후보 창이 열립니다.",
	["overlay.respawn.body"] = "서버 리스폰 마감 후 복귀 입력을 사용할 수 있습니다.",
	["overlay.afk.title"] = "자리 비움 경고",
	["overlay.afk.body"] = "의미 있는 입력을 하면 경고가 초기화됩니다. 마감 시 정지됩니다.",
	["overlay.bag.title"] = "가방 가득 참",
	["overlay.bag.body"] = "8초 교체 제안이 끝나기 전에 슬롯을 선택하세요.",
	["overlay.bag.expiry"] = "8초 · 이동과 대시는 계속 사용할 수 있습니다",
	["overlay.craft.title"] = "제단 채널",
	["overlay.craft.body"] = "서버가 2.5초 채널을 관리합니다. 이동과 취소 규칙을 확인하세요.",
	["overlay.shop.title"] = "인터미션 상점",
	["overlay.shop.body"] = "획득 재고와 외형을 확정된 가격과 함께 표시합니다. 비활성 상품은 숨깁니다.",
	["profile.loading"] = "프로필 불러오는 중",
	["profile.retry"] = "프로필 없음 · 재시도",
	["result.confirmed"] = "서버 확정",
	["status.cooldownReady"] = "준비",
	["status.phaseLocked"] = "페이즈 잠김",
	["copy.unavailable"] = "표시할 수 없는 내용",
}

local Catalogs: { [string]: Catalog } = table.freeze({
	en = table.freeze(English),
	ko = table.freeze(Korean),
})

local VisibleKeys: { string } = {}
for key in pairs(English) do
	table.insert(VisibleKeys, key)
end
table.sort(VisibleKeys)
table.freeze(VisibleKeys)

local function diagnose(locale: string, key: string): Diagnostic
	local catalog = Catalogs[locale]
	if catalog == nil then
		return { ok = false, code = "LOCALIZATION_LOCALE_UNKNOWN", locale = locale, key = key }
	end
	if catalog[key] == nil then
		return { ok = false, code = "LOCALIZATION_KEY_UNKNOWN", locale = locale, key = key }
	end
	return { ok = true, code = "LOCALIZATION_OK", locale = locale, key = key }
end

local function translate(locale: string, key: string, overrides: { [string]: string }?): string
	if overrides ~= nil then
		local override = overrides[key]
		if type(override) == "string" and override ~= "" then
			return override
		end
	end
	local catalog = Catalogs[locale]
	if catalog ~= nil then
		local localized = catalog[key]
		if localized ~= nil then
			return localized
		end
	end
	local fallback = English[key]
	if fallback ~= nil then
		return fallback
	end
	return if locale == "ko" then Korean["copy.unavailable"] else English["copy.unavailable"]
end

local function validateVisibleKeys(keys: { string }): Coverage
	local missing: { string } = {}
	local localeCounts: { [string]: number } = { en = 0, ko = 0 }
	for _, key in ipairs(keys) do
		for locale, catalog in pairs(Catalogs) do
			local copy = catalog[key]
			if copy == nil or copy == "" then
				table.insert(missing, `{locale}:{key}`)
			else
				localeCounts[locale] += 1
			end
		end
	end
	table.sort(missing)
	return {
		ok = #missing == 0,
		visibleKeyCount = #keys,
		localeCounts = localeCounts,
		missing = missing,
	}
end

return table.freeze({
	Catalogs = Catalogs,
	VisibleKeys = VisibleKeys,
	translate = translate,
	diagnose = diagnose,
	validateVisibleKeys = validateVisibleKeys,
})
