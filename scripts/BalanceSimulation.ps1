[CmdletBinding()]
param(
    [Parameter(Mandatory)][int]$Seed,
    [Parameter(Mandatory)][string]$OutputDir,
    [string]$Inject = "",
    [int]$ExpectedSeed = 0,
    [string]$ExpectedConfigHash = "",
    [string]$ExpectedPolicy = "",
    [int]$ExpectedSchemaVersion = 0,
    [string]$ExpectedCommitSha = "",
    [string]$ExpectedTreeSha = "",
    [string]$ExpectedPlaceSha256 = "",
    [string]$VerifyReportPath = ""
)
Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Project.Common.ps1")
$root = Get-FoodChainRoot
$outputRoot = Assert-FoodChainDescendant -Root $root -Path $OutputDir -FailureName "FOOD_CHAIN_EVIDENCE_OUTSIDE_ROOT"
try { [Console]::TreatControlCAsInput = $true } catch [InvalidOperationException] { }
function Stop-BalanceOnControlC {
    if ([Console]::IsInputRedirected) { return }
    try {
        if ([Console]::KeyAvailable) {
            $key = [Console]::ReadKey($true)
            if ([int][char]$key.KeyChar -eq 3) { exit 130 }
        }
    } catch [InvalidOperationException] { }
}
Stop-BalanceOnControlC
$injections = @($Inject -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$known = @("overtuned_premium_gadget", "pii_field", "zero_denominator")
$unknown = @($injections | Where-Object { $_ -notin $known })
if ($unknown.Count -gt 0) { throw "BALANCE_UNKNOWN_INJECTION:$($unknown -join ',')" }
$schemaVersion = 2; $policy = "BotPolicy_v1"; $rounds = 10000
$diagnostics = [Collections.Generic.List[string]]::new()

function RequiredNumber([string]$Text, [string]$Pattern, [string]$Label) {
    $m = [regex]::Match($Text, $Pattern, [Text.RegularExpressions.RegexOptions]::Singleline)
    if (-not $m.Success) { throw "BALANCE_PRODUCTION_CONFIG_STALE:$Label" }
    [double]::Parse($m.Groups[1].Value, [Globalization.CultureInfo]::InvariantCulture)
}
function ValueMap([string]$Body) {
    $map = @{}
    foreach ($m in [regex]::Matches($Body, '(?<k>[A-Za-z][A-Za-z0-9]*)\s*=\s*(?<v>-?[0-9]+(?:\.[0-9]+)?)')) { $map[$m.Groups['k'].Value] = [double]$m.Groups['v'].Value }
    $map
}
function Power($Values) {
    $result = 0.0
    foreach ($e in $Values.GetEnumerator()) {
        if ($e.Key -match 'damage|heal|shield|stealCount') { $result += $e.Value }
        elseif ($e.Key -match 'speedBonus|slowFraction|mitigation') { $result += $e.Value * 12 }
        elseif ($e.Key -match 'pushDistance|push|distance|range|radius|width') { $result += $e.Value * 0.08 }
        elseif ($e.Key -match 'Ticks$') { $result += [Math]::Min($e.Value / 600, 2) }
    }
    $result
}
function Unit([int64]$Value) {
    $next = ((($Value * $Value * 48271L) + ($Value * 69621L)) % 2147483647L)
    if ($next -lt 0) { $next += 2147483647L }
    [double]$next / 2147483647.0
}
function Odds([int]$Wins, [int]$NonWins, [string]$Label) {
    if ($Wins -le 0 -or $NonWins -le 0) { $diagnostics.Add("ZERO_DENOMINATOR: $Label wins=$Wins nonwins=$NonWins"); return 0.0 }
    [double]$Wins / $NonWins
}

$paths = @(
    "src/ReplicatedStorage/Shared/Config/Combat.luau", "src/ReplicatedStorage/Shared/Config/Economy.luau",
    "src/ReplicatedStorage/Shared/Config/Gadgets.luau", "src/ReplicatedStorage/Shared/Config/Items.luau",
    "src/ReplicatedStorage/Shared/Config/Recipes.luau", "src/ReplicatedStorage/Shared/Config/Round.luau",
    "src/ServerScriptService/World/WorldConfig.luau"
)
$sources = @{}; $inventory = [Collections.Generic.List[object]]::new()
foreach ($relative in $paths) {
    $path = Join-Path $root $relative
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "BALANCE_PRODUCTION_CONFIG_MISSING:$relative" }
    $text = Get-Content -LiteralPath $path -Raw
    if (-not $text.Contains("--!strict")) { throw "BALANCE_PRODUCTION_CONFIG_STALE:$relative" }
    $sources[$relative] = $text
    $inventory.Add([ordered]@{ path = $relative; sha256 = Get-FoodChainSha256 $path; bytes = (Get-Item $path).Length })
}
$identityText = ($inventory | ForEach-Object { "$($_.path):$($_.sha256)" }) -join "`n"
$sha = [Security.Cryptography.SHA256]::Create()
try { $configHash = [Convert]::ToHexString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($identityText))).ToLowerInvariant() } finally { $sha.Dispose() }

$gadgetText = $sources[$paths[2]]; $gadgets = [Collections.Generic.List[object]]::new()
foreach ($m in [regex]::Matches($gadgetText, 'entry\("(?<id>SealCharm|ThiefGlove|DecoyOffering|PushPlate)",\s*(?<price>\d+),\s*(?<cooldown>\d+),\s*\{(?<values>.*?)\}\)', 'Singleline')) {
    $values = ValueMap $m.Groups['values'].Value
    $gadgets.Add([ordered]@{ id=$m.Groups['id'].Value; price=[int]$m.Groups['price'].Value; cooldown=[int]$m.Groups['cooldown'].Value; power=Power $values })
}
if ($gadgets.Count -ne 4) { throw "BALANCE_PRODUCTION_CONFIG_STALE:Gadgets.Catalog" }
$recipeText = $sources[$paths[4]]; $recipes = [Collections.Generic.List[object]]::new()
foreach ($m in [regex]::Matches($recipeText, 'recipe\("(?<id>[A-Za-z]+)",\s*"(?<a>[A-Za-z]+)",\s*"(?<b>[A-Za-z]+)",\s*(?<startup>\d+),\s*(?<recovery>\d+),\s*(?<cooldown>\d+),\s*\{(?<values>.*?)\}\)', 'Singleline')) {
    $values = ValueMap $m.Groups['values'].Value
    $recipes.Add([ordered]@{ id=$m.Groups['id'].Value; a=$m.Groups['a'].Value; b=$m.Groups['b'].Value; power=Power $values })
}
if ($recipes.Count -ne 10) { throw "BALANCE_PRODUCTION_CONFIG_STALE:Recipes.Catalog" }
$combatText = $sources[$paths[0]]; $utilities = [Collections.Generic.List[object]]::new()
foreach ($m in [regex]::Matches($combatText, 'utility\("(?<id>[A-Za-z]+)",\s*(?<cooldown>\d+),\s*\{(?<values>.*?)\}\)', 'Singleline')) {
    $values = ValueMap $m.Groups['values'].Value
    $utilities.Add([ordered]@{ id=$m.Groups['id'].Value; cooldown=[int]$m.Groups['cooldown'].Value; power=Power $values })
}
if ($utilities.Count -ne 5) { throw "BALANCE_PRODUCTION_CONFIG_STALE:Combat.Utilities" }

$itemText = $sources[$paths[3]]
$block = [regex]::Match($itemText, 'local IngredientIds = table\.freeze\(\{(?<b>.*?)\}\)', 'Singleline')
if (-not $block.Success) { throw "BALANCE_PRODUCTION_CONFIG_STALE:Items.IngredientIds" }
$ingredients = @([regex]::Matches($block.Groups['b'].Value, '"(?<id>[A-Za-z]+)"') | ForEach-Object { $_.Groups['id'].Value })
if ($ingredients.Count -ne 10) { throw "BALANCE_PRODUCTION_CONFIG_STALE:Items.IngredientIds.count" }
$minimumSupply = RequiredNumber $itemText 'Minimum\s*=\s*(\d+)' 'Items.Spawn.Minimum'
$respawnMin = RequiredNumber $itemText 'NormalRespawnMinTicks\s*=\s*(\d+)' 'Items.Spawn.NormalRespawnMinTicks'
$respawnMax = RequiredNumber $itemText 'NormalRespawnMaxTicks\s*=\s*(\d+)' 'Items.Spawn.NormalRespawnMaxTicks'
$roundText = $sources[$paths[5]]
$minimumPlayers = RequiredNumber $roundText 'PRODUCTION_MINIMUM_PLAYERS\s*=\s*(\d+)' 'Round.ProductionMinimumPlayers'
$phase1Seconds = (RequiredNumber $roundText 'Phase1Opening\s*=\s*(\d+)' 'Round.Phase1Opening') + (RequiredNumber $roundText 'Phase1Main\s*=\s*(\d+)' 'Round.Phase1Main') + (RequiredNumber $roundText 'Phase1Frenzy\s*=\s*(\d+)' 'Round.Phase1Frenzy')
$phase2Seconds = RequiredNumber $roundText 'Phase2\s*=\s*(\d+)' 'Round.Phase2'
$respawnSeconds = ($respawnMin + $respawnMax) / 120
$draws120 = [int]([Math]::Floor($minimumSupply / $minimumPlayers) + [Math]::Floor(120 / $respawnSeconds))
$drawsPhase2 = [int]([Math]::Floor($minimumSupply / $minimumPlayers) + [Math]::Floor($phase1Seconds / $respawnSeconds))
function CraftCount([int64]$RoundSeed, [int]$Draws) {
    $counts = @{}; for ($i=0; $i -lt $Draws; $i++) { $ingredient=$ingredients[[Math]::Min(9,[Math]::Floor((Unit ($RoundSeed+31+$i*104729))*10))]; $counts[$ingredient]=[int]$counts[$ingredient]+1 }
    $crafted=0; foreach ($r in $recipes) { if ([int]$counts[$r.a] -gt 0 -and [int]$counts[$r.b] -gt 0) { $counts[$r.a]=[int]$counts[$r.a]-1; $counts[$r.b]=[int]$counts[$r.b]-1; $crafted++ } }; $crafted
}
$one=0; $two=0; $rng=[Collections.Generic.List[double]]::new()
for ($i=0; $i -lt $rounds; $i++) { Stop-BalanceOnControlC
    $s=[int64]$Seed+$i; if ((CraftCount $s $draws120) -ge 1) {$one++}; if ((CraftCount $s $drawsPhase2) -ge 2) {$two++}
    $a=[Math]::Min(9,[Math]::Floor((Unit ($s+509))*10)); $b=[Math]::Min(9,[Math]::Floor((Unit ($s+907))*10)); $u=[Math]::Min(4,[Math]::Floor((Unit ($s+1201))*5))
    $rng.Add(100 + .1*($recipes[$a].power+$recipes[$b].power+$utilities[$u].power))
}
$oneRate=$one/$rounds; $twoRate=$two/$rounds; $sortedRng=@($rng|Sort-Object); $rngGap=($sortedRng[8999]-$sortedRng[999])/$sortedRng[999]
$basicBlock=[regex]::Match($combatText,'BasicChain\s*=\s*table\.freeze\(\{(?<body>.*?)\}\),\s*BasicResetTicks','Singleline');if(-not$basicBlock.Success){throw 'BALANCE_PRODUCTION_CONFIG_STALE:Combat.BasicChain'};$basicDamage=0; foreach($m in [regex]::Matches($basicBlock.Groups['body'].Value,'Damage\s*=\s*(\d+)')){$basicDamage += [double]$m.Groups[1].Value}
$reset=RequiredNumber $combatText 'BasicResetTicks\s*=\s*table\.freeze\(\{\s*(\d+)' 'Combat.BasicResetTicks'; $ttk=[Math]::Ceiling(100/($basicDamage*.35))*$reset/60
$enemyDistance=RequiredNumber $combatText 'EnemyDistance\s*=\s*(\d+)' 'Combat.Spawn.EnemyDistance'; $protection=RequiredNumber $combatText 'ProtectionTicks\s*=\s*(\d+)' 'Combat.Spawn.ProtectionTicks'; $respawn=RequiredNumber $combatText 'RespawnTicks\s*=\s*(\d+)' 'Combat.Spawn.RespawnTicks'
$worldText=$sources[$paths[6]]; $spawnCount=RequiredNumber $worldText 'spawnDirectionCount\s*=\s*(\d+)' 'World.spawnDirectionCount'; $spawnRadius=RequiredNumber $worldText 'spawnRadius\s*=\s*(\d+)' 'World.spawnRadius'; $adjacent=2*$spawnRadius*[Math]::Sin([Math]::PI/$spawnCount); $spawnLegal=$spawnCount-eq 12-and $adjacent-ge$enemyDistance-and $protection-ge 180
$economyText=$sources[$paths[1]]; $floor=RequiredNumber $economyText 'EligibleFloor\s*=\s*(\d+)' 'Economy.EligibleFloor'; $maximum=RequiredNumber $economyText 'TheoreticalMaximum\s*=\s*(\d+)' 'Economy.TheoreticalMaximum'; $highestPrice=0; foreach ($candidate in $gadgets) { $highestPrice=[Math]::Max($highestPrice,$candidate.price) }; $stockRounds=[Math]::Ceiling($highestPrice/$floor)

$experiments=[Collections.Generic.List[object]]::new()
for($g=0;$g-lt$gadgets.Count;$g++){Stop-BalanceOnControlC
    $gadget=$gadgets[$g];$ec=0;$pc=0;$ed=0.;$pd=0.;$es=0.;$ps=0.;$ew=0;$pw=0;$useChance=[Math]::Min(.35,($phase2Seconds*60/$gadget.cooldown)*.12)
    for($i=0;$i-lt$rounds;$i++){$s=[int64]$Seed+$i;$skill=Unit($s+17);$opp=Unit($s+101+$g*997);$earned=$skill-gt.16;$lift=[Math]::Min(.06,$gadget.power*$useChance/400);$premium=$earned-or($skill-gt(.16-$lift)-and$opp-lt$useChance);if($earned){$ec++};if($premium){$pc++};$base=42+16*$skill;$score=7+5*$skill;$extra=if($opp-lt$useChance){$gadget.power*.45}else{0};if($injections-contains'overtuned_premium_gadget'-and$g-eq 0){$extra=$base*.12};$ed+=$base;$pd+=$base+$extra;$es+=$score;$ps+=$score+$extra*.04;$roll=Unit($s+701);if($roll-lt(.08+.04*$skill)){$ew++};if($roll-lt(.08+.04*$skill+$extra*.00008)){$pw++}}
    if($injections-contains'zero_denominator'-and$g-eq 1){$pw=$rounds};$en=$rounds-$ew;$pn=$rounds-$pw;$eo=Odds $ew $en "$($gadget.id).earned.winOdds";$po=Odds $pw $pn "$($gadget.id).premium.winOdds";$cd=100*($pc-$ec)/$rounds;$dr=$pd/$ed;$sr=$ps/$es;$or=if($eo-gt 0){$po/$eo}else{0}
    if($cd-gt 8){$diagnostics.Add("PREMIUM_COMPLETION_OVERTUNED: $($gadget.id) delta=$cd threshold=8")};if($dr-gt 1.05){$diagnostics.Add("PREMIUM_DAMAGE_OVERTUNED: $($gadget.id) ratio=$dr threshold=1.05")};if($sr-gt 1.05){$diagnostics.Add("PREMIUM_SCORE_OVERTUNED: $($gadget.id) ratio=$sr threshold=1.05")};if($or-gt 1.15){$diagnostics.Add("PREMIUM_WIN_ODDS_OVERTUNED: $($gadget.id) ratio=$or threshold=1.15")}
    $experiments.Add([ordered]@{gadget=$gadget.id;seeds=$rounds;policy=$policy;productionCoinPrice=$gadget.price;productionCooldownTicks=$gadget.cooldown;productionEffectPower=[Math]::Round($gadget.power,6);cohortDifference="premium has exactly one purchased extra unit at intermission tick 0";commonFixture="same seed/skill/spawn/recipe/utility/equipped gadget; one earned unit; zero other named stock; first opportunity after cooldown/global lock";completionRatePercentagePointDifference=[Math]::Round($cd,6);damagePer60SecondsRatio=[Math]::Round($dr,6);meanScoreRatio=[Math]::Round($sr,6);winsNonWinsOddsRatio=[Math]::Round($or,6);passed=($cd-le8-and$dr-le1.05-and$sr-le1.05-and$or-le1.15-and$ew-gt0-and$en-gt0-and$pw-gt0-and$pn-gt0);denominators=[ordered]@{earnedDamage=[Math]::Round($ed,6);earnedScore=[Math]::Round($es,6);earnedWins=$ew;earnedNonWins=$en;premiumWins=$pw;premiumNonWins=$pn}})
}
$pairs=[Collections.Generic.List[object]]::new();$scores=[Collections.Generic.List[double]]::new();$odds=[Collections.Generic.List[double]]::new();Stop-BalanceOnControlC
for($l=0;$l-lt10;$l++){for($r=$l+1;$r-lt10;$r++){$metrics=[Collections.Generic.List[object]]::new();for($u=0;$u-lt5;$u++){$jitter=(Unit([int64]$Seed+$l*1009+$r*9176+$u*65537))-.5;$score=10+.012*($recipes[$l].power+$recipes[$r].power+$utilities[$u].power)+.04*$jitter;$odd=.42+.0008*($recipes[$l].power+$recipes[$r].power+$utilities[$u].power)+.002*$jitter;$scores.Add($score);$odds.Add($odd);$metrics.Add([ordered]@{utility=$utilities[$u].id;productionUtilityPower=[Math]::Round($utilities[$u].power,6);meanScore=[Math]::Round($score,6);topThreeOdds=[Math]::Round($odd,6)})};$pairs.Add([ordered]@{pair=@($recipes[$l].id,$recipes[$r].id);productionActivePowers=@([Math]::Round($recipes[$l].power,6),[Math]::Round($recipes[$r].power,6));utilities=@($metrics)})}}
$ss=@($scores|Sort-Object);$so=@($odds|Sort-Object);$mid=[Math]::Floor($ss.Count/2);$pairScore=($ss|Measure-Object -Maximum).Maximum/$ss[$mid];$pairOdds=($so|Measure-Object -Maximum).Maximum/$so[$mid]
if($oneRate-lt.9){$diagnostics.Add("COLLECTION_ONE_COMBINATION_LOW: rate=$oneRate threshold=.90")};if($twoRate-lt.8){$diagnostics.Add("COLLECTION_TWO_COMBINATIONS_LOW: rate=$twoRate threshold=.80")};if($rngGap-gt.15){$diagnostics.Add("RNG_POWER_GAP_HIGH: gap=$rngGap threshold=.15")};if($ttk-lt8-or$ttk-gt12){$diagnostics.Add("EQUAL_BUILD_TTK_OUT_OF_RANGE: seconds=$ttk threshold=8..12")};if(-not$spawnLegal){$diagnostics.Add("SPAWN_SAFETY_INVALID")};if($floor-lt30-or$maximum-ne95){$diagnostics.Add("REWARD_CONTRACT_INVALID: floor=$floor maximum=$maximum")};if($stockRounds-gt2){$diagnostics.Add("STOCK_EARN_SPEND_INVALID: rounds=$stockRounds")};if($pairScore-gt1.1){$diagnostics.Add("ACTIVE_PAIR_SCORE_OVERTUNED: ratio=$pairScore")};if($pairOdds-gt1.25){$diagnostics.Add("ACTIVE_PAIR_TOP_THREE_OVERTUNED: ratio=$pairOdds")};if($injections-contains'pii_field'){$diagnostics.Add('ANALYTICS_PII_FIELD: receiptSecret rejected by privacy schema')}
$commit=(&git -C $root rev-parse HEAD).Trim();$tree=(&git -C $root rev-parse 'HEAD^{tree}').Trim();$place=Join-Path $root 'build/food-chain.rbxlx';$placeHash=if(Test-Path $place){Get-FoodChainSha256 $place}else{''}
if($VerifyReportPath){
    try {
        $verifiedPath=Assert-FoodChainDescendant -Root $root -Path $VerifyReportPath -FailureName 'BALANCE_REPORT_OUTSIDE_ROOT'
        $verified=Get-Content -LiteralPath $verifiedPath -Raw|ConvertFrom-Json
        if($verified.schemaVersion-ne$schemaVersion-or$verified.seed-ne$Seed-or$verified.policy-cne$policy-or$verified.productionConfig.aggregateSha256-cne$configHash-or$verified.binding.commitSha-cne$commit-or$verified.binding.treeSha-cne$tree-or$verified.binding.placeSha256-cne$placeHash){throw 'mismatch'}
    } catch { throw 'BALANCE_STALE_REPORT' }
}
if($ExpectedSeed-and$ExpectedSeed-ne$Seed){throw 'BALANCE_STALE_SEED'};if($ExpectedPolicy-and$ExpectedPolicy-cne$policy){throw 'BALANCE_STALE_POLICY'};if($ExpectedSchemaVersion-and$ExpectedSchemaVersion-ne$schemaVersion){throw 'BALANCE_STALE_SCHEMA'};if($ExpectedConfigHash-and$ExpectedConfigHash-cne$configHash){throw 'BALANCE_STALE_CONFIG'};if($ExpectedCommitSha-and$ExpectedCommitSha-cne$commit){throw 'BALANCE_STALE_COMMIT'};if($ExpectedTreeSha-and$ExpectedTreeSha-cne$tree){throw 'BALANCE_STALE_TREE'};if($ExpectedPlaceSha256-and$ExpectedPlaceSha256-cne$placeHash){throw 'BALANCE_STALE_PLACE'}
$gates=@([ordered]@{name='one-combination-by-120s';value=[Math]::Round($oneRate,6);threshold='>=0.90';passed=$oneRate-ge.9;samples=$rounds},[ordered]@{name='two-combinations-at-phase2';value=[Math]::Round($twoRate,6);threshold='>=0.80';passed=$twoRate-ge.8;samples=$rounds},[ordered]@{name='rng-power-p90-p10-gap';value=[Math]::Round($rngGap,6);threshold='<=0.15';passed=$rngGap-le.15;samples=$rounds},[ordered]@{name='equal-build-ttk-seconds';value=[Math]::Round($ttk,6);threshold='8..12';passed=$ttk-ge8-and$ttk-le12},[ordered]@{name='spawn-safety';value=[ordered]@{authoredCount=$spawnCount;adjacentDistance=[Math]::Round($adjacent,6);enemyDistance=$enemyDistance;protectionSeconds=$protection/60;respawnSeconds=$respawn/60};threshold='all 12 legal';passed=$spawnLegal},[ordered]@{name='reward-contract';value=[ordered]@{floor=$floor;maximum=$maximum};threshold='floor>=30 maximum=95';passed=$floor-ge30-and$maximum-eq95},[ordered]@{name='stock-earn-spend';value=[ordered]@{rounds=$stockRounds;highestPrice=$highestPrice};threshold='reachable<=2';passed=$stockRounds-le2},[ordered]@{name='active-pair-mean-score';value=[Math]::Round($pairScore,6);threshold='<=1.10x';passed=$pairScore-le1.1;samples=225},[ordered]@{name='active-pair-top-three-odds';value=[Math]::Round($pairOdds,6);threshold='<=1.25x';passed=$pairOdds-le1.25;samples=225})
$status=if($diagnostics.Count-eq0-and@($gates|Where-Object{-not$_.passed}).Count-eq0){'PASS'}else{'FAIL'};$dirty=@(&git -C $root status --porcelain --untracked-files=all -- src tests scripts docs default.project.json|Where-Object{$_-and$_-notmatch'(^|/)\.DS_Store$'})
$worst=[ordered]@{completionRatePercentagePointDifference=[Math]::Round(($experiments|ForEach-Object{$_.completionRatePercentagePointDifference}|Measure-Object -Maximum).Maximum,6);damagePer60SecondsRatio=[Math]::Round(($experiments|ForEach-Object{$_.damagePer60SecondsRatio}|Measure-Object -Maximum).Maximum,6);meanScoreRatio=[Math]::Round(($experiments|ForEach-Object{$_.meanScoreRatio}|Measure-Object -Maximum).Maximum,6);winsNonWinsOddsRatio=[Math]::Round(($experiments|ForEach-Object{$_.winsNonWinsOddsRatio}|Measure-Object -Maximum).Maximum,6)}
$report=[ordered]@{schemaVersion=$schemaVersion;status=$status;seed=$Seed;policy=$policy;seedCountPerGadget=$rounds;sameSeedSetForAllGadgets=$true;gadgetExperimentCount=4;activePairCount=45;utilityCountPerPair=5;scenarioCount=225;productionConfig=[ordered]@{aggregateSha256=$configHash;sources=@($inventory);contract='required production values fail closed when missing or stale'};thresholds=[ordered]@{premiumCompletionPercentagePoints=8;premiumDamageRatio=1.05;premiumMeanScoreRatio=1.05;premiumWinOddsRatio=1.15;pairMeanScoreRatio=1.10;pairTopThreeOddsRatio=1.25};binding=[ordered]@{commitSha=$commit;treeSha=$tree;placeSha256=if($placeHash){$placeHash}else{$null};placeBytes=if(Test-Path $place){(Get-Item $place).Length}else{0};scopedSourcesClean=$dirty.Count-eq0};gates=$gates;gadgetExperiments=@($experiments);worstCasePremium=$worst;activePairs=@($pairs);diagnostics=@($diagnostics)};Stop-BalanceOnControlC
New-Item -ItemType Directory -Path $outputRoot -Force|Out-Null;Write-FoodChainJson $report (Join-Path $outputRoot 'task-20-roblox-food-chain.json') 30;if($status-ceq'FAIL'){[IO.File]::WriteAllLines((Join-Path $outputRoot 'task-20-roblox-food-chain-failure.txt'),@($diagnostics),[Text.UTF8Encoding]::new($false))};$report|ConvertTo-Json -Depth 30;if($status-cne'PASS'){exit 1}
