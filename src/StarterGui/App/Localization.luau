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
	["status.ready"] = "READY",
	["status.safe"] = "SAFE",
	["status.contested"] = "CONTESTED",
	["status.disabled"] = "EMPTY",
	["status.equipped"] = "EQUIPPED",
	["status.available"] = "AVAILABLE",
	["hud.health"] = "HEALTH",
	["hud.score"] = "SCORE",
	["hud.ingredients"] = "INGREDIENTS",
	["hud.active"] = "ACTIVE",
	["hud.inventory"] = "RECIPES",
	["hud.team"] = "TEAM",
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
	["status.ready"] = "준비",
	["status.safe"] = "안전",
	["status.contested"] = "경합 중",
	["status.disabled"] = "비어 있음",
	["status.equipped"] = "장착됨",
	["status.available"] = "사용 가능",
	["hud.health"] = "체력",
	["hud.score"] = "점수",
	["hud.ingredients"] = "재료",
	["hud.active"] = "액티브",
	["hud.inventory"] = "조합식",
	["hud.team"] = "팀",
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
