param(
    [string]$Script = 'musicdl_gui.leno',
    [string]$Exe = 'dist\LenoMusic.exe',
    [int]$Frames = 400,
    [int]$TimeoutSec = 120,
    [switch]$SkipPack
)

# ============================================================================
# LenoMusic 发布门禁
#   1) 打包（leno.exe -p --onefile）
#   2) 干净环境启动：PATH 只留 System32，LOCALAPPDATA 用隔离临时目录
#      —— 模拟"没装 MinGW / 没有开发环境"的用户机器
#   3) 扫描解包出的所有原生 DLL 导入表
#      —— 出现 libgcc / libstdc++ / libwinpthread / VC 运行库 ⇒ 直接失败
#
# 背景：0.2.6 曾因 image_native.dll 动态依赖 libgcc_s_seh-1.dll，
#       开发机 PATH 里有 MinGW 所以正常，换机后几十个用户启动即闪退。
# ============================================================================

$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
$lenoExe = Join-Path $repo '..\Leno\build\leno.exe'
$exeFull = Join-Path $repo $Exe

function Fail([string]$Message) {
    Write-Host ("[check] FAIL: " + $Message) -ForegroundColor Red
    exit 1
}

function Get-PeImportNames([string]$Path) {
    $bytes = [IO.File]::ReadAllBytes($Path)
    if ($bytes.Length -lt 0x40) { throw "不是有效 PE：$Path" }
    $pe = [BitConverter]::ToInt32($bytes, 0x3C)
    if ($pe -le 0 -or ($pe + 24) -ge $bytes.Length) { throw "PE 头无效：$Path" }
    if ([BitConverter]::ToUInt32($bytes, $pe) -ne 0x00004550) { throw "不是 PE 文件：$Path" }

    $numSec = [BitConverter]::ToUInt16($bytes, $pe + 6)
    $optSize = [BitConverter]::ToUInt16($bytes, $pe + 20)
    $opt = $pe + 24
    $magic = [BitConverter]::ToUInt16($bytes, $opt)
    $dd = $opt + $(if ($magic -eq 0x20B) { 112 } else { 96 })
    $impRva = [BitConverter]::ToUInt32($bytes, $dd + 8)
    if ($impRva -eq 0) { return @() }
    $secTab = $opt + $optSize

    function Rva-ToOff([uint32]$Rva) {
        for ($i = 0; $i -lt $numSec; $i++) {
            $s = $secTab + $i * 40
            $va = [BitConverter]::ToUInt32($bytes, $s + 12)
            $virtSize = [BitConverter]::ToUInt32($bytes, $s + 8)
            $rawSize = [BitConverter]::ToUInt32($bytes, $s + 16)
            $raw = [BitConverter]::ToUInt32($bytes, $s + 20)
            $span = [Math]::Max($virtSize, $rawSize)
            if ($Rva -ge $va -and $Rva -lt ($va + $span)) { return [int]($Rva - $va + $raw) }
        }
        return -1
    }

    $names = New-Object System.Collections.Generic.List[string]
    $off = Rva-ToOff $impRva
    while ($off -ge 0 -and ($off + 20) -le $bytes.Length) {
        $nameRva = [BitConverter]::ToUInt32($bytes, $off + 12)
        if ($nameRva -eq 0) { break }
        $no = Rva-ToOff $nameRva
        if ($no -lt 0 -or $no -ge $bytes.Length) { break }
        $e = $no
        while ($e -lt $bytes.Length -and $bytes[$e] -ne 0) { $e++ }
        $names.Add([Text.Encoding]::ASCII.GetString($bytes, $no, $e - $no))
        $off += 20
    }
    return $names
}

Push-Location $repo
try {
    if (-not $SkipPack) {
        Write-Host "[check] 打包 $Script ..."
        & $lenoExe -p --onefile $Script
        if ($LASTEXITCODE -ne 0) { Fail "打包失败（exit=$LASTEXITCODE）" }
        Copy-Item (Join-Path $repo 'dist\musicdl_gui.exe') $exeFull -Force
    }
    if (-not (Test-Path $exeFull)) { Fail "找不到产物：$exeFull" }
    Write-Host ("[check] 产物: {0} ({1:N0} 字节)" -f $exeFull, (Get-Item $exeFull).Length)

    # ---- 干净环境启动 ----
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ("leno_release_check_" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $tmp | Out-Null
    $log = Join-Path $tmp 'run.log'
    $oldPath = $env:PATH
    $oldLocal = $env:LOCALAPPDATA
    $oldLog = $env:LENO_LOG
    $oldDdl = $env:DDLOPEN
    $oldAuto = $env:DAUTO
    $exitCode = -1
    try {
        $env:PATH = 'C:\Windows\System32;C:\Windows'
        $env:LOCALAPPDATA = $tmp
        $env:LENO_LOG = $log
        $env:DDLOPEN = 'stay'
        $env:DAUTO = "$Frames"
        $p = Start-Process -FilePath $exeFull -PassThru
        if (-not $p.WaitForExit($TimeoutSec * 1000)) {
            try { $p.Kill() } catch { }
            throw "启动超时（${TimeoutSec}s），可能卡在原生库加载"
        }
        $exitCode = $p.ExitCode
    } finally {
        $env:PATH = $oldPath
        $env:LOCALAPPDATA = $oldLocal
        $env:LENO_LOG = $oldLog
        $env:DDLOPEN = $oldDdl
        $env:DAUTO = $oldAuto
    }

    if ($exitCode -ne 0) {
        Write-Host ("[check] 隔离目录保留供排查：" + $tmp)
        Fail "干净环境启动失败（exit=$exitCode）"
    }
    if (-not (Test-Path $log)) {
        Write-Host ("[check] 隔离目录保留供排查：" + $tmp)
        Fail "没有生成运行日志，窗口连启动路径都没走到"
    }
    $logText = Get-Content $log -Raw
    if ($logText -notmatch '\[ddlopen\] 通过') {
        Write-Host ("[check] 日志：" + $log)
        $logText -split "`n" | Select-Object -First 20 | ForEach-Object { Write-Host ("    " + $_) }
        Fail "窗口未确认打开（日志缺少 ddlopen 通过标记）"
    }
    Write-Host "[check] 干净环境启动: PASS（exit=0，窗口已打开）"

    # ---- DLL 依赖扫描 ----
    $dlls = @(Get-ChildItem $tmp -Recurse -Filter *.dll -File)
    if ($dlls.Count -eq 0) {
        Write-Host ("[check] 隔离目录保留供排查：" + $tmp)
        Fail "没有解包出任何原生 DLL"
    }
    $bad = '(?i)^(libgcc_s.*\.dll|libstdc\+\+-6\.dll|libwinpthread-1\.dll|msvcp\d+.*\.dll|vcruntime\d+.*\.dll|vcomp\d+.*\.dll|concrt\d+.*\.dll|ucrtbased\.dll|msvcrtd\.dll)$'
    $system = '^(?i)(kernel32|user32|gdi32|advapi32|shell32|ole32|oleaut32|bcrypt|crypt32|secur32|ws2_32|iphlpapi|wldap32|normaliz|usp10|rpcrt4|setupapi|winmm|imm32|version|sdl3|kernelbase|ntdll|msvcrt|ucrtbase)\.dll$|^api-ms-win-|^ext-ms-win-'
    $badHits = New-Object System.Collections.Generic.List[string]
    foreach ($dll in $dlls) {
        $imports = Get-PeImportNames $dll.FullName
        foreach ($name in $imports) {
            if ($name -match $bad) {
                $badHits.Add(("{0} -> {1}" -f $dll.Name, $name))
            } elseif ($name -notmatch $system) {
                Write-Host ("[check] WARN 未知依赖: {0} -> {1}" -f $dll.Name, $name) -ForegroundColor Yellow
            }
        }
    }
    if ($badHits.Count -gt 0) {
        Write-Host ("[check] 隔离目录保留供排查：" + $tmp)
        $badHits | ForEach-Object { Write-Host ("    " + $_) }
        Fail "发现不可分发的运行库依赖（换干净机器会闪退）"
    }
    Write-Host ("[check] DLL 依赖扫描: PASS（{0} 个 DLL，无 libgcc / libstdc++ / libwinpthread / VC 运行库依赖）" -f $dlls.Count)

    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host "[check] 发布门禁全部通过"
    exit 0
} catch {
    Fail $_.Exception.Message
} finally {
    Pop-Location
}
