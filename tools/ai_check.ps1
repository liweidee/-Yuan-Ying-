[CmdletBinding()]
param(
    [ValidateSet('staged', 'quick', 'full')]
    [string]$Mode = 'quick',
    [switch]$SelfTest
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $repoRoot
$maxNewDartLines = 1500
$localPathPattern =
    '(?i)(?:(?<![A-Za-z0-9_/\\.-])[A-Z]:\\|(?<![\w.])/(?:Users|home|root)/)'

function Fail([string]$Message) {
    Write-Host ""
    Write-Host "✗ AI 门禁失败：$Message" -ForegroundColor Red
    exit 1
}

function Test-LocalAbsolutePath([string]$Text) {
    return [regex]::IsMatch($Text, $localPathPattern)
}

function Invoke-AiCheckSelfTest {
    $cases = @(
        @{
            Name = 'Dart package path'
            Text = "import 'package:yuanying/modules/home/views/home_page.dart';"
            Expected = $false
        },
        @{
            Name = 'Application route'
            Text = "static const String home = '/home';"
            Expected = $false
        },
        @{
            Name = 'URL path'
            Text = "final url = 'https://example.com/home/views';"
            Expected = $false
        },
        @{
            Name = 'Windows user path'
            Text = "final path = r'C:\Users\alice\demo.dart';"
            Expected = $true
        },
        @{
            Name = 'Windows drive path'
            Text = "final path = 'D:\Media\video.mp4';"
            Expected = $true
        },
        @{
            Name = 'macOS user path'
            Text = "final path = '/Users/alice/demo.dart';"
            Expected = $true
        },
        @{
            Name = 'Linux user path'
            Text = "final path = '/home/alice/demo.dart';"
            Expected = $true
        },
        @{
            Name = 'Linux root path'
            Text = "final path = '/root/demo.dart';"
            Expected = $true
        }
    )

    $failures = @()
    foreach ($case in $cases) {
        $actual = Test-LocalAbsolutePath $case.Text
        if ($actual -ne $case.Expected) {
            $failures += (
                "$($case.Name): expected $($case.Expected), got $actual"
            )
        }
    }

    if ($failures.Count -gt 0) {
        $failures | ForEach-Object { Write-Host "  ✗ $_" -ForegroundColor Red }
        Fail '本机绝对路径识别自检失败'
    }

    Write-Host '✓ 本机绝对路径识别自检通过（8 个用例）' -ForegroundColor Green
}

function Get-GitOutput([string[]]$Arguments) {
    $previousErrorAction = $ErrorActionPreference
    $ErrorActionPreference = 'SilentlyContinue'
    $output = @(& git @Arguments 2>$null)
    $exitCode = $LASTEXITCODE
    $ErrorActionPreference = $previousErrorAction
    if ($exitCode -ne 0) {
        Fail "git $($Arguments -join ' ') 执行失败（exit $exitCode）"
    }
    return $output
}

function Get-RepoFiles {
    $tracked = @(Get-GitOutput @('diff', '--name-only', 'HEAD', '--'))
    $untracked = @(
        Get-GitOutput @('ls-files', '--others', '--exclude-standard')
    )
    return @($tracked + $untracked |
        Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
        ForEach-Object { $_.Replace('\', '/') } |
        Sort-Object -Unique)
}

function Get-NewDartFiles {
    if ($Mode -eq 'staged') {
        $added = @(
            Get-GitOutput @(
                'diff', '--cached', '--name-only', '--diff-filter=A', '--',
                '*.dart'
            )
        )
        $untracked = @()
    } else {
        $added = @(
            Get-GitOutput @(
                'diff', '--name-only', '--diff-filter=A', 'HEAD', '--',
                '*.dart'
            )
        )
        $untracked = @(
            Get-GitOutput @(
                'ls-files', '--others', '--exclude-standard', '--', '*.dart'
            )
        )
    }
    return @($added + $untracked |
        Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
        ForEach-Object { $_.Replace('\', '/') } |
        Sort-Object -Unique)
}

function Get-GateContent([string]$Path) {
    if ($Mode -eq 'staged') {
        return (Get-GitOutput @('show', ":$Path")) -join "`n"
    }
    return Get-Content -Raw -Encoding UTF8 (Join-Path $repoRoot $Path)
}

function Get-StagedDartFiles {
    $staged = @(
        Get-GitOutput @(
            'diff', '--cached', '--name-only', '--diff-filter=ACMR', '--',
            '*.dart'
        )
    )
    return @($staged |
        Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
        ForEach-Object { $_.Replace('\', '/') } |
        Sort-Object -Unique)
}

function Invoke-Flutter([string[]]$Arguments, [string]$Label) {
    $previousErrorAction = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & flutter @Arguments
    $exitCode = $LASTEXITCODE
    $ErrorActionPreference = $previousErrorAction
    if ($exitCode -ne 0) {
        Fail "$Label 未通过（exit $exitCode）"
    }
    Write-Host "✓ $Label 通过" -ForegroundColor Green
}

function Enable-WindowsDebugNativeDependencies {
    if (-not $IsWindows -and $env:OS -ne 'Windows_NT') {
        return
    }
    $debugRunner = Join-Path $repoRoot 'build/windows/x64/runner/Debug'
    if (Test-Path $debugRunner) {
        $env:PATH = "$debugRunner;$env:PATH"
        Write-Host "✓ 测试原生依赖：$debugRunner" -ForegroundColor Green
    }
}

function Invoke-AnalyzerRatchet {
    param(
        [switch]$AllFiles,
        [string[]]$Targets = @()
    )

    $baselinePath = Join-Path $repoRoot 'tools/analyzer_baseline.json'
    if (-not (Test-Path $baselinePath)) {
        Fail '缺少 tools/analyzer_baseline.json'
    }
    $baselineData = Get-Content -Raw -Encoding UTF8 $baselinePath |
        ConvertFrom-Json
    $baseline = @{}
    foreach ($property in $baselineData.files.PSObject.Properties) {
        $baseline[$property.Name.Replace('\', '/')] = [int]$property.Value
    }

    if (-not $AllFiles) {
        $Targets = @($Targets |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
            ForEach-Object { $_.Replace('\', '/') } |
            Where-Object { $_ -notlike 'lib/modules/net_cloud/upstream/*' } |
            Where-Object { Test-Path (Join-Path $repoRoot $_) } |
            Sort-Object -Unique)
        if ($Targets.Count -eq 0) {
            Write-Host '✓ analyzer 棘轮：本次没有 Dart 改动，跳过' `
                -ForegroundColor Green
            return
        }
    }

    $logPath = Join-Path ([IO.Path]::GetTempPath()) (
        "yuan_ai_analyzer_$PID-$([guid]::NewGuid().ToString('N')).log"
    )
    $analyzeArgs = @('analyze', '--no-pub', "--write=$logPath")
    if (-not $AllFiles) {
        $analyzeArgs += $Targets
    }

    $previousErrorAction = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & flutter @analyzeArgs 2>&1 | Out-Null
    $exitCode = $LASTEXITCODE
    $ErrorActionPreference = $previousErrorAction

    if (-not (Test-Path $logPath)) {
        Fail "analyzer 未生成结果文件（exit $exitCode）"
    }

    $prefix = $repoRoot.TrimEnd('\') + '\'
    $issues = @(Get-Content -Encoding UTF8 $logPath |
        ForEach-Object {
            if ($_ -match '^\[(info|warning|error)\] (.*) \((.+):(\d+):(\d+)\)$') {
                $path = $Matches[3]
                if ($path.StartsWith(
                    $prefix,
                    [StringComparison]::OrdinalIgnoreCase
                )) {
                    $path = $path.Substring($prefix.Length)
                }
                [pscustomobject]@{
                    Path = $path.Replace('\', '/')
                    Line = [int]$Matches[4]
                    Column = [int]$Matches[5]
                    Severity = $Matches[1]
                    Message = $Matches[2]
                }
            }
        } |
        Sort-Object Path, Line, Column, Severity, Message -Unique)
    [IO.File]::Delete($logPath)

    if ($exitCode -ne 0 -and $issues.Count -eq 0) {
        Fail "analyzer 执行失败（exit $exitCode）"
    }

    $counts = @{}
    foreach ($group in ($issues | Group-Object Path)) {
        $counts[$group.Name] = $group.Count
    }

    $increases = @()
    foreach ($path in $counts.Keys) {
        $allowed = if ($baseline.ContainsKey($path)) { $baseline[$path] } else { 0 }
        if ($counts[$path] -gt $allowed) {
            $increases += [pscustomobject]@{
                Path = $path
                Current = $counts[$path]
                Allowed = $allowed
            }
        }
    }

    if ($increases.Count -gt 0) {
        Write-Host ''
        Write-Host 'analyzer 问题数超过棘轮基线：' -ForegroundColor Red
        $increases | Sort-Object Path | Format-Table -AutoSize | Out-String |
            Write-Host
        foreach ($increase in $increases | Select-Object -First 3) {
            Write-Host "  $($increase.Path) 当前问题：" -ForegroundColor Yellow
            $issues |
                Where-Object { $_.Path -eq $increase.Path } |
                Select-Object -First 12 |
                ForEach-Object {
                    Write-Host (
                        "    [$($_.Severity)] $($_.Line):$($_.Column) " +
                        $_.Message
                    )
                }
        }
        Fail '本次改动新增了 analyzer 问题；新文件必须为零，既有文件不得增加'
    }

    $scope = if ($AllFiles) { '全仓' } else { '改动面' }
    Write-Host "✓ analyzer 棘轮（$scope）未增加问题" -ForegroundColor Green
}

Write-Host "== 源影 AI 开发门禁（$Mode）==" -ForegroundColor Cyan

if ($SelfTest) {
    Invoke-AiCheckSelfTest
    exit 0
}

if (-not (Test-Path 'CLAUDE.md')) {
    Fail '缺少 CLAUDE.md（规则唯一真源）'
}
if (-not (Test-Path 'AGENTS.md')) {
    Fail '缺少 AGENTS.md（Codex 规则镜像）'
}

$claude = [IO.File]::ReadAllText((Join-Path $repoRoot 'CLAUDE.md'))
$agents = [IO.File]::ReadAllText((Join-Path $repoRoot 'AGENTS.md'))
if ($claude -cne $agents) {
    Fail 'CLAUDE.md 与 AGENTS.md 不一致；只改 CLAUDE.md，再通过钩子同步镜像'
}
Write-Host '✓ 规则双文件一致' -ForegroundColor Green

$previousErrorAction = $ErrorActionPreference
$ErrorActionPreference = 'SilentlyContinue'
$versionLines = @(& flutter --version 2>&1)
$versionExitCode = $LASTEXITCODE
$ErrorActionPreference = $previousErrorAction
if ($versionExitCode -ne 0) {
    Fail '无法执行 flutter --version'
}
$flutterLine = $versionLines | Select-Object -First 1
if ($flutterLine -notmatch '^Flutter 3\.44\.1\b') {
    Fail "Flutter 版本必须是 3.44.1，当前输出：$flutterLine"
}
Write-Host '✓ Flutter 3.44.1' -ForegroundColor Green

foreach ($file in Get-NewDartFiles) {
    # 上游隔离移植目录保持 Wenxi 原始文件边界，不套用源影新增代码的
    # 1,500 行拆分门槛；许可证与来源由该目录 NOTICE 记录。
    if ($file -like 'lib/modules/net_cloud/upstream/*') {
        continue
    }
    if ($Mode -ne 'staged' -and -not (Test-Path (Join-Path $repoRoot $file))) {
        continue
    }
    $lineCount = (Get-GateContent $file).Split("`n").Count
    if ($lineCount -gt $maxNewDartLines) {
        Fail "新增 Dart 文件超过 $maxNewDartLines 行（$lineCount）：$file"
    }
}

$forbiddenPatterns = @(
    @{ Name = 'Get.forceAppUpdate()'; Pattern = 'Get\.forceAppUpdate\s*\(' },
    @{ Name = 'performReassemble()'; Pattern = 'performReassemble\s*\(' }
)
$diffArguments = if ($Mode -eq 'staged') {
    @('diff', '--cached', '--unified=0', '--', '*.dart')
} else {
    @('diff', '--unified=0', 'HEAD', '--', '*.dart')
}
$diffLines = @(Get-GitOutput $diffArguments |
    Where-Object { $_ -match '^\+' -and $_ -notmatch '^\+\+\+' })

foreach ($item in $forbiddenPatterns) {
    if ($diffLines | Select-String -Pattern $item.Pattern -Quiet) {
        Fail "改动新增了禁用项：$($item.Name)"
    }
}

foreach ($file in Get-NewDartFiles) {
    if ($file -like 'lib/modules/net_cloud/upstream/*') {
        continue
    }
    if ($Mode -ne 'staged' -and -not (Test-Path (Join-Path $repoRoot $file))) {
        continue
    }
    $content = Get-GateContent $file
    foreach ($item in $forbiddenPatterns) {
        if ($content -match $item.Pattern) {
            Fail "新增文件包含禁用项 $($item.Name)：$file"
        }
    }
    if ($file -match '^lib/' -and (Test-LocalAbsolutePath $content)) {
        Fail "新增生产代码包含本机绝对路径：$file"
    }
}
Write-Host '✓ 静态规则检查通过' -ForegroundColor Green

$changedDart = @(
    Get-RepoFiles | Where-Object { $_ -match '\.dart$' }
)
$stagedDart = @(Get-StagedDartFiles)

if ($Mode -eq 'staged') {
    Invoke-AnalyzerRatchet -Targets $stagedDart
    Write-Host ''
    Write-Host 'AI 暂存区门禁通过。' -ForegroundColor Green
    exit 0
}

if ($Mode -eq 'full') {
    Invoke-AnalyzerRatchet -AllFiles
    Enable-WindowsDebugNativeDependencies
    Invoke-Flutter -Arguments @('test', '--no-pub') -Label '全量 flutter test'
    Write-Host ""
    Write-Host "AI 完整门禁通过。" -ForegroundColor Green
    exit 0
}

Invoke-AnalyzerRatchet -Targets $changedDart
Enable-WindowsDebugNativeDependencies

$changed = Get-RepoFiles
$testFiles = [System.Collections.Generic.HashSet[string]]::new()

foreach ($file in $changed) {
    if ($file -match '^test/.+_test\.dart$') {
        [void]$testFiles.Add($file)
        continue
    }

    if ($file -match '^lib/modules/([^/]+)/') {
        $module = $Matches[1]
        $moduleTests = "test/modules/$module"
        if (Test-Path $moduleTests) {
            Get-ChildItem $moduleTests -Recurse -File -Filter '*_test.dart' |
                ForEach-Object {
                    [void]$testFiles.Add(
                        $_.FullName.Substring($repoRoot.Length + 1).Replace('\', '/'))
                }
        }
        continue
    }

    if ($file -match '^lib/t4/') {
        if (Test-Path 'test/t4') {
            Get-ChildItem 'test/t4' -Recurse -File -Filter '*_test.dart' |
                ForEach-Object {
                    [void]$testFiles.Add(
                        $_.FullName.Substring($repoRoot.Length + 1).Replace('\', '/'))
                }
        }
        continue
    }

    if ($file -match '^lib/services/media_proxy/') {
        if (Test-Path 'test/services/media_proxy_server_test.dart') {
            [void]$testFiles.Add('test/services/media_proxy_server_test.dart')
        }
        continue
    }

    if ($file -match '^lib/services/([^/]+)/' -and $Matches[1] -ne 'media_proxy') {
        $service = $Matches[1]
        $serviceTests = "test/services/$service"
        if (Test-Path $serviceTests) {
            Get-ChildItem $serviceTests -Recurse -File -Filter '*_test.dart' |
                ForEach-Object {
                    [void]$testFiles.Add(
                        $_.FullName.Substring($repoRoot.Length + 1).Replace('\', '/'))
                }
        }
    }
}

if ($testFiles.Count -eq 0 -and (Test-Path 'test/app_compile_smoke_test.dart')) {
    [void]$testFiles.Add('test/app_compile_smoke_test.dart')
}

if ($testFiles.Count -gt 0) {
    $testArgs = @('test', '--no-pub') + @($testFiles | Sort-Object)
    Invoke-Flutter -Arguments $testArgs -Label '改动面 flutter test'
} else {
    Write-Host '! 未定位到改动面测试；本次只执行静态分析' -ForegroundColor Yellow
}

Write-Host ""
Write-Host "AI 快速门禁通过。交付前请执行 -Mode full。" -ForegroundColor Green
