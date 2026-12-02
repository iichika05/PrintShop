param([switch]$Clean)

$root = $PSScriptRoot
$issues = New-Object System.Collections.Generic.List[string]
function Warn($m) { $script:issues.Add($m); Write-Host "  [!]  $m" -ForegroundColor Yellow }
function Ok($m)   { Write-Host "  [ok] $m" -ForegroundColor Green }

Write-Host "`nPrintShop doctor — $root`n"

$notBuild = { $_.FullName -notmatch '\\(bin|obj|\.vs)\\' }
$projects = Get-ChildItem $root -Recurse -Filter *.csproj | Where-Object $notBuild

# 1. every project file must be valid XML
foreach ($p in $projects) {
    try { [xml](Get-Content $p.FullName -Raw) | Out-Null; Ok "$($p.Name) is valid XML" }
    catch { Warn "$($p.Name) is NOT valid XML — overwrite it with the complete file from the guide ($($_.Exception.Message))" }
}

# 2. shared library
$shared = $projects | Where-Object Name -eq 'PrintShop.Shared.csproj' | Select-Object -First 1
if ($shared) {
    $t = Get-Content $shared.FullName -Raw
    if ($t -notmatch '<RootNamespace>PrintShop</RootNamespace>') { Warn "PrintShop.Shared.csproj: RootNamespace must be PrintShop" }
    foreach ($pkg in 'MudBlazor', 'Microsoft.EntityFrameworkCore.Sqlite', 'MiniExcel', 'Microsoft.AspNetCore.Components.Web') {
        if ($t -notmatch [regex]::Escape($pkg)) { Warn "PrintShop.Shared.csproj: package $pkg is missing" }
    }
    $sharedDir = Split-Path $shared.FullName
    foreach ($f in 'Components\App.razor', 'Components\Pages\Error.razor') {
        if (Test-Path (Join-Path $sharedDir $f)) { Warn "PrintShop.Shared\$f must not exist (App.razor belongs only to the web project; Error.razor was deleted)" }
    }
    $imp = Join-Path $sharedDir 'Components\_Imports.razor'
    if (-not (Test-Path $imp)) { Warn "PrintShop.Shared\Components\_Imports.razor is missing" }
    elseif ((Get-Content $imp -Raw) -notmatch '@using MudBlazor') { Warn "Shared _Imports.razor lacks '@using MudBlazor' (and EF Core / PrintShop.* usings) — use the full file from the guide" }
} else { Warn "PrintShop.Shared.csproj not found" }

# 3. android project
$maui = $projects | Where-Object Name -eq 'PrintShop.Maui.csproj' | Select-Object -First 1
if ($maui) {
    $t = Get-Content $maui.FullName -Raw
    $mauiDir = Split-Path $maui.FullName
    if ($t -match 'net9\.0-(ios|maccatalyst|windows)') { Warn "PrintShop.Maui.csproj still targets iOS/Mac/Windows — keep only net9.0-android" }
    if ($t -notmatch 'PrintShop\.Shared') { Warn "PrintShop.Maui.csproj has no ProjectReference to PrintShop.Shared" }
    foreach ($d in 'iOS', 'MacCatalyst', 'Windows', 'Tizen') {
        if (Test-Path (Join-Path $mauiDir "Platforms\$d")) { Warn "PrintShop.Maui\Platforms\$d exists — delete it" }
    }
    if (Test-Path (Join-Path $mauiDir 'Components')) { Warn "PrintShop.Maui\Components exists — delete it (the UI lives in PrintShop.Shared)" }
    if (-not (Test-Path (Join-Path $mauiDir 'Platforms\Android\Resources\xml\update_paths.xml'))) { Warn "Missing Platforms\Android\Resources\xml\update_paths.xml (needed by the updater)" }
} else { Warn "PrintShop.Maui.csproj not found" }

# 4. exactly one App.razor, in the web project
$apps = Get-ChildItem $root -Recurse -Filter App.razor | Where-Object $notBuild
if ($apps.Count -eq 1) { Ok "one App.razor" } else { Warn ("Expected exactly one App.razor (web project) but found {0}:`n         {1}" -f $apps.Count, ($apps.FullName -join "`n         ")) }

# 5. web host wiring
$prog = Get-ChildItem $root -Recurse -Filter Program.cs | Where-Object { $_.FullName -notmatch '\\(bin|obj)\\' -and $_.FullName -notmatch 'Maui' } | Select-Object -First 1
if ($prog -and (Get-Content $prog.FullName -Raw) -notmatch 'AddAdditionalAssemblies') { Warn "Web Program.cs needs .AddAdditionalAssemblies(typeof(Routes).Assembly) or every page 404s" }

# 6. repository hygiene
$gi = Join-Path $root '.gitignore'
if (-not (Test-Path $gi)) { Warn ".gitignore missing — you may be committing bin/obj and your keystore" }
else {
    $g = Get-Content $gi -Raw
    foreach ($e in 'bin', 'obj', '.vs', 'keystore', 'App_Data') { if ($g -notmatch [regex]::Escape($e)) { Warn ".gitignore does not mention '$e'" } }
}
if (Get-Command git -ErrorAction SilentlyContinue) {
    $tracked = git -C $root ls-files "*.keystore" 2>$null
    if ($tracked) { Warn "A signing keystore is tracked by git ($tracked). Remove it from the repo — anyone could sign fake updates with it." }
}

if ($Clean) {
    Get-ChildItem $root -Recurse -Directory -Force | Where-Object { $_.Name -in 'bin', 'obj', '.vs' } |
        ForEach-Object { Remove-Item $_.FullName -Recurse -Force -ErrorAction SilentlyContinue }
    Write-Host "`n  Cleaned bin / obj / .vs" -ForegroundColor Cyan
}

Write-Host ""
if ($issues.Count -eq 0) { Write-Host "No known problems found. If Visual Studio still shows errors: close it, run .\doctor.ps1 -Clean, reopen, rebuild." -ForegroundColor Green }
else { Write-Host "$($issues.Count) problem(s) found. Fix them (or paste this output to me), then run -Clean and rebuild." -ForegroundColor Yellow }