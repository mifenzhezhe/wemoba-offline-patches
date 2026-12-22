using namespace Mono.Cecil
using namespace Mono.Cecil.Cil

param([Parameter(Mandatory)][ModuleDefinition] $game)

function Find-Method($type, $name, $paramCount = -1) {
    $matches = @($game.GetType($type).Methods.Where({
        $_.Name -eq $name -and ($paramCount -lt 0 -or $_.Parameters.Count -eq $paramCount)
    }))
    if ($matches.Count -ne 1) {
        throw "Unexpected method count ($($matches.Count)) for $type.$name"
    }
    $matches[0]
}

function Find-MemberRef($declaringType, $name, [string[]] $paramTypes = @()) {
    $refs = @($game.GetMemberReferences().Where({
        $_ -is [MethodReference] -and
        $_.DeclaringType.FullName -eq $declaringType -and
        $_.Name -eq $name -and
        $_.Parameters.Count -eq $paramTypes.Count
    }))
    if ($paramTypes.Count -gt 0) {
        $refs = @($refs.Where({
            $ok = $true
            for ($p = 0; $p -lt $paramTypes.Count; $p++) {
                if ($_.Parameters[$p].ParameterType.FullName -ne $paramTypes[$p]) {
                    $ok = $false
                    break
                }
            }
            $ok
        }))
    }
    if ($refs.Count -lt 1) {
        throw "Missing MethodReference $declaringType::$name($($paramTypes -join ', '))"
    }
    $refs[0]
}

function Expand-ShortBranches($body) {
    foreach ($instruction in $body.Instructions) {
        switch ($instruction.OpCode.Code) {
            ([Code]::Br_S)      { $instruction.OpCode = [OpCodes]::Br }
            ([Code]::Brfalse_S) { $instruction.OpCode = [OpCodes]::Brfalse }
            ([Code]::Brtrue_S)  { $instruction.OpCode = [OpCodes]::Brtrue }
            ([Code]::Beq_S)     { $instruction.OpCode = [OpCodes]::Beq }
            ([Code]::Bge_S)     { $instruction.OpCode = [OpCodes]::Bge }
            ([Code]::Bgt_S)     { $instruction.OpCode = [OpCodes]::Bgt }
            ([Code]::Ble_S)     { $instruction.OpCode = [OpCodes]::Ble }
            ([Code]::Blt_S)     { $instruction.OpCode = [OpCodes]::Blt }
            ([Code]::Bne_Un_S)  { $instruction.OpCode = [OpCodes]::Bne_Un }
            ([Code]::Bge_Un_S)  { $instruction.OpCode = [OpCodes]::Bge_Un }
            ([Code]::Bgt_Un_S)  { $instruction.OpCode = [OpCodes]::Bgt_Un }
            ([Code]::Ble_Un_S)  { $instruction.OpCode = [OpCodes]::Ble_Un }
            ([Code]::Blt_Un_S)  { $instruction.OpCode = [OpCodes]::Blt_Un }
            ([Code]::Leave_S)   { $instruction.OpCode = [OpCodes]::Leave }
        }
    }
}

function Set-ReturnConstInt($method, [int] $value) {
    $method.Body.Variables.Clear()
    $method.Body.ExceptionHandlers.Clear()
    $method.Body.InitLocals = $false
    $method.Body.Instructions.Clear()
    $il = $method.Body.GetILProcessor()
    $il.Append($il.Create([OpCodes]::Ldc_I4, $value))
    $il.Append($il.Create([OpCodes]::Ret))
}

function Forward-InstanceVoid($method, $target) {
    $method.Body.Variables.Clear()
    $method.Body.ExceptionHandlers.Clear()
    $method.Body.InitLocals = $false
    $method.Body.Instructions.Clear()
    $il = $method.Body.GetILProcessor()
    $il.Append($il.Create([OpCodes]::Ldarg_0))
    $il.Append($il.Create([OpCodes]::Call, $target))
    $il.Append($il.Create([OpCodes]::Ret))
}

# 1. Offline arena defending bots pick a uniformly random owned skin (reservoir sampling, zero extra allocations).
$arena = $game.GetType('LocalArena18')
$lineup = Find-Method 'LocalArena18' 'Lineup' 3
$getOwnSkins = Find-Method 'HeroSkinMgr' 'GetOwnSkinList' 0
$getHeroIdBySkin = Find-Method 'HeroSkinMgr' 'GetHeroIdBySkinId' 1
$randRangeInt = Find-MemberRef 'UnityEngine.Random' 'Range' @('System.Int32', 'System.Int32')
$listIntTypeName = 'System.Collections.Generic.List`1<System.Int32>'
$listCount = Find-MemberRef $listIntTypeName 'get_Count' @()
$listItem = Find-MemberRef $listIntTypeName 'get_Item' @('System.Int32')

$existingHelper = @($arena.Methods.Where({ $_.Name -eq 'PickBotSkin' }))
if ($existingHelper.Count -ne 0) {
    throw 'LocalArena18.PickBotSkin already exists'
}

$pickBotSkin = [MethodDefinition]::new(
    'PickBotSkin',
    [MethodAttributes]'Private,Static,HideBySig',
    $game.TypeSystem.Int32
)
$pickBotSkin.Parameters.Add([ParameterDefinition]::new('heroId', [ParameterAttributes]::None, $game.TypeSystem.Int32))
$arena.Methods.Add($pickBotSkin)
$pickBotSkin.Body.InitLocals = $true

$vList = [VariableDefinition]::new($getOwnSkins.ReturnType)
$vPicked = [VariableDefinition]::new($game.TypeSystem.Int32)
$vSeen = [VariableDefinition]::new($game.TypeSystem.Int32)
$vIdx = [VariableDefinition]::new($game.TypeSystem.Int32)
$vSkinId = [VariableDefinition]::new($game.TypeSystem.Int32)
foreach ($v in $vList, $vPicked, $vSeen, $vIdx, $vSkinId) {
    $pickBotSkin.Body.Variables.Add($v)
}

$il = $pickBotSkin.Body.GetILProcessor()
$retZero = $il.Create([OpCodes]::Ldc_I4_0)
$loopBody = $il.Create([OpCodes]::Ldloc, $vList)
$loopNext = $il.Create([OpCodes]::Ldloc, $vIdx)
$loopCond = $il.Create([OpCodes]::Ldloc, $vIdx)
$retPicked = $il.Create([OpCodes]::Ldloc, $vPicked)

$il.Emit([OpCodes]::Call, $getOwnSkins)
$il.Emit([OpCodes]::Stloc, $vList)
$il.Emit([OpCodes]::Ldloc, $vList)
$il.Emit([OpCodes]::Brfalse, $retZero)
$il.Emit([OpCodes]::Ldc_I4_0)
$il.Emit([OpCodes]::Stloc, $vPicked)
$il.Emit([OpCodes]::Ldc_I4_0)
$il.Emit([OpCodes]::Stloc, $vSeen)
$il.Emit([OpCodes]::Ldc_I4_0)
$il.Emit([OpCodes]::Stloc, $vIdx)
$il.Emit([OpCodes]::Br, $loopCond)

$il.Append($loopBody)
$il.Emit([OpCodes]::Ldloc, $vIdx)
$il.Emit([OpCodes]::Callvirt, $listItem)
$il.Emit([OpCodes]::Stloc, $vSkinId)
$il.Emit([OpCodes]::Ldloc, $vSkinId)
$il.Emit([OpCodes]::Ldc_I4_0)
$il.Emit([OpCodes]::Ble, $loopNext)
$il.Emit([OpCodes]::Ldloc, $vSkinId)
$il.Emit([OpCodes]::Call, $getHeroIdBySkin)
$il.Emit([OpCodes]::Ldarg_0)
$il.Emit([OpCodes]::Bne_Un, $loopNext)
$il.Emit([OpCodes]::Ldloc, $vSeen)
$il.Emit([OpCodes]::Ldc_I4_1)
$il.Emit([OpCodes]::Add)
$il.Emit([OpCodes]::Stloc, $vSeen)
$il.Emit([OpCodes]::Ldc_I4_0)
$il.Emit([OpCodes]::Ldloc, $vSeen)
$il.Emit([OpCodes]::Call, $randRangeInt)
$il.Emit([OpCodes]::Brtrue, $loopNext)
$il.Emit([OpCodes]::Ldloc, $vSkinId)
$il.Emit([OpCodes]::Stloc, $vPicked)

$il.Append($loopNext)
$il.Emit([OpCodes]::Ldc_I4_1)
$il.Emit([OpCodes]::Add)
$il.Emit([OpCodes]::Stloc, $vIdx)

$il.Append($loopCond)
$il.Emit([OpCodes]::Ldloc, $vList)
$il.Emit([OpCodes]::Callvirt, $listCount)
$il.Emit([OpCodes]::Blt, $loopBody)

$il.Append($retPicked)
$il.Emit([OpCodes]::Ret)
$il.Append($retZero)
$il.Emit([OpCodes]::Ret)

# Patch V54's `if (!usePlayerSkins) continue;` branch in LocalArena18.Lineup so:
# - true branch keeps player-selected skin via GetUseSkinId and jumps over the bot branch to $afterBranch
# - false branch calls PickBotSkin(heroId) and writes SkinList[i]
Expand-ShortBranches $lineup.Body
$ins = $lineup.Body.Instructions
$patchedLineup = $false
for ($i = 0; $i + 3 -lt $ins.Count; $i++) {
    if ($ins[$i].OpCode.Code -eq [Code]::Ldarg_2 -and
        $ins[$i + 1].OpCode.Code -eq [Code]::Brfalse) {
        $skinListField = $ins[$i + 3].Operand
        if (!$skinListField -or $skinListField.Name -ne 'SkinList') {
            throw 'Unexpected SkinList instruction pattern in LocalArena18.Lineup'
        }
        $afterBranch = $ins[$i + 1].Operand
        $il = $lineup.Body.GetILProcessor()
        $botCall = $il.Create([OpCodes]::Ldloc_1)
        $ins[$i + 1].Operand = $botCall
        # Jump out of the true branch so player-selected skins are never overwritten by PickBotSkin.
        $il.InsertBefore($afterBranch, $il.Create([OpCodes]::Br, $afterBranch))
        $il.InsertBefore($afterBranch, $botCall)
        $il.InsertBefore($afterBranch, $il.Create([OpCodes]::Ldfld, $skinListField))
        $il.InsertBefore($afterBranch, $il.Create([OpCodes]::Ldloc_2))
        $il.InsertBefore($afterBranch, $il.Create([OpCodes]::Ldarg_0))
        $il.InsertBefore($afterBranch, $il.Create([OpCodes]::Ldloc_2))
        $il.InsertBefore($afterBranch, $il.Create([OpCodes]::Ldelem_I4))
        $il.InsertBefore($afterBranch, $il.Create([OpCodes]::Call, $pickBotSkin))
        $il.InsertBefore($afterBranch, $il.Create([OpCodes]::Stelem_I4))
        $patchedLineup = $true
        break
    }
}
if (!$patchedLineup) {
    throw 'Could not locate V54 usePlayerSkins branch in LocalArena18.Lineup'
}

# 2. Rotate all 10 bundled UI_BG_*.bytes hero backgrounds on startup via PlayerPrefs["HeroAdvertise"].
$loadGif = Find-Method 'MainEntryCtrl' 'LoadMainUIGifConfig' 0
$prefsGetInt = Find-MemberRef 'UnityEngine.PlayerPrefs' 'GetInt' @('System.String', 'System.Int32')
$prefsSetInt = Find-MemberRef 'UnityEngine.PlayerPrefs' 'SetInt' @('System.String', 'System.Int32')
$prefsSave = Find-MemberRef 'UnityEngine.PlayerPrefs' 'Save' @()

$bgKeys = @(
    'UI_BG_jgns', 'UI_BG_ydn', 'UI_BG_szs', 'UI_BG_jlns', 'UI_BG_aywz',
    'UI_BG_lfe',  'UI_BG_xsm', 'UI_BG_zltj', 'UI_BG_djzs', 'UI_BG_srzs'
)

$loadGif.Body.Variables.Clear()
$loadGif.Body.ExceptionHandlers.Clear()
$loadGif.Body.InitLocals = $true
$loadGif.Body.Instructions.Clear()

$vKeys = [VariableDefinition]::new([ArrayType]::new($game.TypeSystem.String))
$vBgIdx = [VariableDefinition]::new($game.TypeSystem.Int32)
$loadGif.Body.Variables.Add($vKeys)
$loadGif.Body.Variables.Add($vBgIdx)

$il = $loadGif.Body.GetILProcessor()
$idxOk = $il.Create([OpCodes]::Ldstr, 'HeroAdvertise')

$il.Emit([OpCodes]::Ldc_I4, $bgKeys.Count)
$il.Emit([OpCodes]::Newarr, $game.TypeSystem.String)
for ($k = 0; $k -lt $bgKeys.Count; $k++) {
    $il.Emit([OpCodes]::Dup)
    $il.Emit([OpCodes]::Ldc_I4, $k)
    $il.Emit([OpCodes]::Ldstr, $bgKeys[$k])
    $il.Emit([OpCodes]::Stelem_Ref)
}
$il.Emit([OpCodes]::Stloc, $vKeys)

$il.Emit([OpCodes]::Ldstr, 'HeroAdvertise')
$il.Emit([OpCodes]::Ldc_I4_0)
$il.Emit([OpCodes]::Call, $prefsGetInt)
$il.Emit([OpCodes]::Stloc, $vBgIdx)

$resetIdx = $il.Create([OpCodes]::Ldc_I4_0)
$il.Emit([OpCodes]::Ldloc, $vBgIdx)
$il.Emit([OpCodes]::Ldc_I4_0)
$il.Emit([OpCodes]::Blt, $resetIdx)
$il.Emit([OpCodes]::Ldloc, $vBgIdx)
$il.Emit([OpCodes]::Ldc_I4, $bgKeys.Count)
$il.Emit([OpCodes]::Bge, $resetIdx)
$il.Emit([OpCodes]::Br, $idxOk)

$il.Append($resetIdx)
$il.Emit([OpCodes]::Stloc, $vBgIdx)

$il.Append($idxOk)
$il.Emit([OpCodes]::Ldloc, $vBgIdx)
$il.Emit([OpCodes]::Ldc_I4_1)
$il.Emit([OpCodes]::Add)
$il.Emit([OpCodes]::Ldc_I4, $bgKeys.Count)
$il.Emit([OpCodes]::Rem)
$il.Emit([OpCodes]::Call, $prefsSetInt)
$il.Emit([OpCodes]::Call, $prefsSave)

$il.Emit([OpCodes]::Ldloc, $vKeys)
$il.Emit([OpCodes]::Ldloc, $vBgIdx)
$il.Emit([OpCodes]::Ldelem_Ref)
$il.Emit([OpCodes]::Ret)

# 3. Unlock highest graphics tier (PictureToggle=3, LOD=High) and global 60 fps.
Set-ReturnConstInt (Find-Method 'SystemSetingsData' 'get_PictureToggle' 0) 3
Set-ReturnConstInt (Find-Method 'MAMI.LODManager' 'GetLodLevel' 0) 1

$useHighEff = Find-Method 'MAMI.LODManager' 'UseHighEff' 0
Forward-InstanceVoid (Find-Method 'MAMI.LODManager' 'UseMiddleEff' 0) $useHighEff
Forward-InstanceVoid (Find-Method 'MAMI.LODManager' 'UseLowEff' 0) $useHighEff
Forward-InstanceVoid (Find-Method 'MAMI.LODManager' 'AutoLOD' 0) $useHighEff

Set-ReturnConstInt (Find-Method 'SystemSetingsData' 'get_FrameRate' 0) 5

$applySetting = Find-Method 'MAMI.RefreshRateCtrl' 'ApplySetting' 0
$setTargetFrameRate = Find-MemberRef 'UnityEngine.Application' 'set_targetFrameRate' @('System.Int32')
$applySetting.Body.Variables.Clear()
$applySetting.Body.ExceptionHandlers.Clear()
$applySetting.Body.InitLocals = $false
$applySetting.Body.Instructions.Clear()
$il = $applySetting.Body.GetILProcessor()
$il.Append($il.Create([OpCodes]::Ldc_I4_S, [sbyte]60))
$il.Append($il.Create([OpCodes]::Call, $setTargetFrameRate))
$il.Append($il.Create([OpCodes]::Ret))
