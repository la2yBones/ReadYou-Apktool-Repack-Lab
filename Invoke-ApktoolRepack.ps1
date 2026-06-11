param(
    [Parameter(Mandatory = $true)]
    [string] $ApkPath,

    [string] $ProjectRoot,

    [string] $AndroidSdkPath,

    [string] $SigningKeystorePath,

    [string] $KeystoreAlias,

    [string] $KeystoreStorePassword,

    [string] $KeystoreKeyPassword,

    [string] $OutputName = "ReadYou-apktool-lab",

    [string] $ApplicationId = "me.ash.reader",

    [string] $LaunchActivity = "me.ash.reader.infrastructure.android.MainActivity",

    [switch] $InstallAndVerify
)

$ErrorActionPreference = "Stop"

if (-not $ProjectRoot) {
    $ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
}

function Write-Step {
    param([string] $Message)
    Write-Host ""
    Write-Host "==> $Message"
}

function Resolve-Executable {
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [string] $EnvironmentVariable
    )

    if ($EnvironmentVariable) {
        $environmentItem = Get-Item -LiteralPath "Env:\$EnvironmentVariable" -ErrorAction SilentlyContinue
        $candidate = if ($environmentItem) { $environmentItem.Value } else { $null }
        if (-not $candidate) {
            return $null
        }
        if (Test-Path -LiteralPath $candidate) {
            return (Resolve-Path -LiteralPath $candidate).Path
        }
        throw "环境变量 $EnvironmentVariable 指向的路径不存在：$candidate"
    }

    $command = Get-Command $Name -ErrorAction SilentlyContinue
    if ($command) {
        return $command.Source
    }

    return $null
}

function Resolve-AndroidSdkPath {
    param(
        [string] $Root,
        [string] $ExplicitPath
    )

    if ($ExplicitPath -and (Test-Path -LiteralPath $ExplicitPath)) {
        return (Resolve-Path -LiteralPath $ExplicitPath).Path
    }

    if ($env:ANDROID_HOME -and (Test-Path -LiteralPath $env:ANDROID_HOME)) {
        return (Resolve-Path -LiteralPath $env:ANDROID_HOME).Path
    }
    if ($env:ANDROID_SDK_ROOT -and (Test-Path -LiteralPath $env:ANDROID_SDK_ROOT)) {
        return (Resolve-Path -LiteralPath $env:ANDROID_SDK_ROOT).Path
    }

    $localProperties = Join-Path $Root "local.properties"
    if (Test-Path -LiteralPath $localProperties) {
        foreach ($line in Get-Content -LiteralPath $localProperties -Encoding utf8) {
            if ($line -match "^sdk\.dir=(.+)$") {
                $sdkPath = ($Matches[1] -replace "\\:", ":") -replace "\\\\", "\"
                if (Test-Path -LiteralPath $sdkPath) {
                    return (Resolve-Path -LiteralPath $sdkPath).Path
                }
            }
        }
    }

    return $null
}

function Resolve-LatestBuildTool {
    param(
        [Parameter(Mandatory = $true)]
        [string] $AndroidSdk,

        [Parameter(Mandatory = $true)]
        [string] $ToolName
    )

    $buildToolsDir = Join-Path $AndroidSdk "build-tools"
    if (-not (Test-Path -LiteralPath $buildToolsDir)) {
        return $null
    }

    $candidates = Get-ChildItem -LiteralPath $buildToolsDir -Directory |
        Sort-Object Name -Descending |
        ForEach-Object {
            $toolPath = Join-Path $_.FullName $ToolName
            if (Test-Path -LiteralPath $toolPath) {
                $toolPath
            }
        }

    return $candidates | Select-Object -First 1
}

function Invoke-Apktool {
    param(
        [Parameter(Mandatory = $true)]
        [string] $ApktoolPath,

        [Parameter(Mandatory = $true)]
        [string[]] $Arguments
    )

    if ($ApktoolPath -like "*.jar") {
        & java -jar $ApktoolPath @Arguments
    } else {
        & $ApktoolPath @Arguments
    }

    if ($LASTEXITCODE -ne 0) {
        throw "APKTool 执行失败，退出码：$LASTEXITCODE"
    }
}

function Write-LabSmali {
    param(
        [Parameter(Mandatory = $true)]
        [string] $SmaliRoot
    )

    $targetDir = Join-Path $SmaliRoot "me\ash\reader\apktoollab"
    New-Item -ItemType Directory -Force -Path $targetDir | Out-Null

    $smali = @'
.class public final Lme/ash/reader/apktoollab/ApktoolLab;
.super Ljava/lang/Object;

.method public static mark(Landroid/content/Context;)V
    .locals 2

    const-string v0, "APKTool Lab"

    const-string v1, "ReadYou repack verification"

    invoke-static {v0, v1}, Landroid/util/Log;->i(Ljava/lang/String;Ljava/lang/String;)I

    const-string v1, "APKTool Lab"

    const/4 v0, 0x0

    invoke-static {p0, v1, v0}, Landroid/widget/Toast;->makeText(Landroid/content/Context;Ljava/lang/CharSequence;I)Landroid/widget/Toast;

    move-result-object v0

    invoke-virtual {v0}, Landroid/widget/Toast;->show()V

    return-void
.end method
'@

    Set-Content -LiteralPath (Join-Path $targetDir "ApktoolLab.smali") -Value $smali -Encoding ascii
}

function Add-MainActivityHook {
    param(
        [Parameter(Mandatory = $true)]
        [string] $DecodedDir
    )

    $mainActivity = Get-ChildItem -LiteralPath $DecodedDir -Recurse -Filter "MainActivity.smali" |
        Where-Object { $_.FullName -like "*me\ash\reader\infrastructure\android\MainActivity.smali" } |
        Select-Object -First 1

    if (-not $mainActivity) {
        throw "未找到 MainActivity.smali，无法插入验证代码。"
    }

    $text = Get-Content -LiteralPath $mainActivity.FullName -Raw -Encoding utf8
    $hook = '    invoke-static {p0}, Lme/ash/reader/apktoollab/ApktoolLab;->mark(Landroid/content/Context;)V'

    if ($text.Contains($hook)) {
        Write-Host "MainActivity 已包含 APKTool Lab hook，跳过重复插入。"
        return $mainActivity.FullName
    }

    $pattern = "(?ms)(\.method[^\r\n]* onCreate\(Landroid/os/Bundle;\)V.*?^\s+\.(?:locals|registers)\s+\d+\s*$)"
    $updated = [regex]::Replace($text, $pattern, "`$1`r`n`r`n$hook", 1)
    if ($updated -eq $text) {
        throw "未找到 MainActivity.onCreate(Bundle)，无法插入验证代码。"
    }

    Set-Content -LiteralPath $mainActivity.FullName -Value $updated -Encoding ascii
    return $mainActivity.FullName
}

function Ensure-DebugKeystore {
    param([string] $KeystorePath)

    if (Test-Path -LiteralPath $KeystorePath) {
        return
    }

    $keytool = Get-Command keytool -ErrorAction SilentlyContinue
    if (-not $keytool) {
        throw "未找到 keytool，且调试 keystore 不存在：$KeystorePath"
    }

    & $keytool.Source -genkeypair `
        -keystore $KeystorePath `
        -storepass android `
        -keypass android `
        -alias androiddebugkey `
        -keyalg RSA `
        -keysize 2048 `
        -validity 10000 `
        -dname "CN=Android Debug,O=Android,C=US"

    if ($LASTEXITCODE -ne 0) {
        throw "生成调试 keystore 失败，退出码：$LASTEXITCODE"
    }
}

function Resolve-RepoKeystoreConfig {
    param([string] $Root)

    $propertiesPath = Join-Path $Root "signature\keystore.properties"
    if (-not (Test-Path -LiteralPath $propertiesPath)) {
        return $null
    }

    $values = @{}
    foreach ($line in Get-Content -LiteralPath $propertiesPath -Encoding utf8) {
        if ($line -match "^\s*([^#][^=]+?)=(.*)$") {
            $values[$Matches[1].Trim()] = $Matches[2].Trim()
        }
    }

    foreach ($required in @("storeFile", "storePassword", "keyPassword", "keyAlias")) {
        if (-not $values.ContainsKey($required)) {
            return $null
        }
    }

    $storeFile = $values["storeFile"]
    if ([System.IO.Path]::IsPathRooted($storeFile)) {
        $storeFile = (Resolve-Path -LiteralPath $storeFile).Path
    } else {
        $candidateRoots = @(
            $Root,
            (Join-Path $Root "app"),
            (Split-Path -Parent $propertiesPath)
        )
        $resolvedStoreFile = $null
        foreach ($candidateRoot in $candidateRoots) {
            $candidate = Join-Path $candidateRoot $storeFile
            if (Test-Path -LiteralPath $candidate) {
                $resolvedStoreFile = (Resolve-Path -LiteralPath $candidate).Path
                break
            }
        }
        if (-not $resolvedStoreFile) {
            return $null
        }
        $storeFile = $resolvedStoreFile
    }

    return @{
        StoreFile = $storeFile
        StorePassword = $values["storePassword"]
        KeyPassword = $values["keyPassword"]
        KeyAlias = $values["keyAlias"]
    }
}

function Resolve-ExplicitKeystoreConfig {
    param(
        [string] $KeystoreFilePath,
        [string] $Alias,
        [string] $StorePassword,
        [string] $KeyPassword
    )

    if (-not $KeystoreFilePath) {
        return $null
    }
    foreach ($required in @(
        @{ Name = "KeystorePath"; Value = $KeystoreFilePath },
        @{ Name = "KeystoreAlias"; Value = $Alias },
        @{ Name = "KeystoreStorePassword"; Value = $StorePassword },
        @{ Name = "KeystoreKeyPassword"; Value = $KeyPassword }
    )) {
        if (-not $required.Value) {
            throw "指定 KeystorePath 时必须同时指定 $($required.Name)。"
        }
    }
    if (-not (Test-Path -LiteralPath $KeystoreFilePath)) {
        throw "指定的 keystore 不存在：$KeystoreFilePath"
    }

    return @{
        StoreFile = (Resolve-Path -LiteralPath $KeystoreFilePath).Path
        StorePassword = $StorePassword
        KeyPassword = $KeyPassword
        KeyAlias = $Alias
    }
}

$resolvedApk = (Resolve-Path -LiteralPath $ApkPath).Path
$timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
$workRoot = Join-Path $PSScriptRoot "build"
$distDir = Join-Path $PSScriptRoot "dist"
$decodedDir = Join-Path $workRoot "decode-$timestamp"
$unsignedApk = Join-Path $distDir "$OutputName-unsigned.apk"
$signedApk = Join-Path $distDir "$OutputName-signed.apk"
$keystorePath = Join-Path $PSScriptRoot "lab-debug.keystore"

Write-Step "检查工具链"
$apktool = Resolve-Executable -Name "apktool" -EnvironmentVariable "APKTOOL"
if (-not $apktool) {
    throw "未找到 apktool。请把 apktool 加入 PATH，或设置环境变量 APKTOOL 指向 apktool.bat / apktool.jar。"
}

$androidSdk = Resolve-AndroidSdkPath -Root $ProjectRoot -ExplicitPath $AndroidSdkPath
if (-not $androidSdk) {
    throw "未找到 Android SDK。请设置 ANDROID_HOME / ANDROID_SDK_ROOT，或在 local.properties 中配置 sdk.dir。"
}

$apksigner = Resolve-LatestBuildTool -AndroidSdk $androidSdk -ToolName "apksigner.bat"
if (-not $apksigner) {
    $apksigner = Resolve-LatestBuildTool -AndroidSdk $androidSdk -ToolName "apksigner"
}
if (-not $apksigner) {
    throw "未找到 apksigner，请安装 Android SDK Build Tools。"
}

New-Item -ItemType Directory -Force -Path $workRoot | Out-Null
New-Item -ItemType Directory -Force -Path $distDir | Out-Null

Write-Host "APKTool: $apktool"
Write-Host "Android SDK: $androidSdk"
Write-Host "apksigner: $apksigner"
Write-Host "输入 APK: $resolvedApk"

Write-Step "使用 APKTool 解包"
Invoke-Apktool -ApktoolPath $apktool -Arguments @("d", $resolvedApk, "-o", $decodedDir)

Write-Step "注入 smali 验证代码"
$mainActivityPath = Add-MainActivityHook -DecodedDir $decodedDir
$smaliRoot = Split-Path (Split-Path (Split-Path (Split-Path (Split-Path (Split-Path $mainActivityPath -Parent) -Parent) -Parent) -Parent) -Parent) -Parent
Write-LabSmali -SmaliRoot $smaliRoot
Write-Host "已修改：$mainActivityPath"

Write-Step "使用 APKTool 重打包"
Invoke-Apktool -ApktoolPath $apktool -Arguments @("b", $decodedDir, "-o", $unsignedApk)

Write-Step "签名 APK"
$explicitKeystore = Resolve-ExplicitKeystoreConfig `
    -KeystoreFilePath $SigningKeystorePath `
    -Alias $KeystoreAlias `
    -StorePassword $KeystoreStorePassword `
    -KeyPassword $KeystoreKeyPassword
$repoKeystore = if ($explicitKeystore) { $explicitKeystore } else { Resolve-RepoKeystoreConfig -Root $ProjectRoot }
if ($repoKeystore) {
    Write-Host "使用仓库签名文件：$($repoKeystore.StoreFile)"
    & $apksigner sign `
        --ks $repoKeystore.StoreFile `
        --ks-key-alias $repoKeystore.KeyAlias `
        --ks-pass "pass:$($repoKeystore.StorePassword)" `
        --key-pass "pass:$($repoKeystore.KeyPassword)" `
        --out $signedApk `
        $unsignedApk
} else {
    Ensure-DebugKeystore -KeystorePath $keystorePath
    & $apksigner sign `
        --ks $keystorePath `
        --ks-pass pass:android `
        --key-pass pass:android `
        --out $signedApk `
        $unsignedApk
}
if ($LASTEXITCODE -ne 0) {
    throw "apksigner 签名失败，退出码：$LASTEXITCODE"
}

& $apksigner verify --verbose $signedApk
if ($LASTEXITCODE -ne 0) {
    throw "apksigner 验签失败，退出码：$LASTEXITCODE"
}

if ($InstallAndVerify) {
    Write-Step "安装并启动验证"
    $adb = Resolve-Executable -Name "adb"
    if (-not $adb) {
        $adb = Join-Path $androidSdk "platform-tools\adb.exe"
    }
    if (-not (Test-Path -LiteralPath $adb)) {
        throw "未找到 adb，请安装 Android SDK Platform Tools 或把 adb 加入 PATH。"
    }

    & $adb install -r $signedApk
    if ($LASTEXITCODE -ne 0) {
        throw "adb install 失败，退出码：$LASTEXITCODE"
    }

    & $adb shell monkey -p $ApplicationId -c android.intent.category.LAUNCHER 1
    if ($LASTEXITCODE -ne 0) {
        throw "启动应用失败，退出码：$LASTEXITCODE"
    }

    Start-Sleep -Seconds 2
    & $adb logcat -d -s "APKTool Lab"
}

Write-Step "完成"
Write-Host "解包目录：$decodedDir"
Write-Host "未签名 APK：$unsignedApk"
Write-Host "已签名 APK：$signedApk"










