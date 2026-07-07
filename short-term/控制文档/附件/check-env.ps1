# =====================================================================
# MSD Course - Environment Self-Check (Day 1)
# Usage:  powershell -ExecutionPolicy Bypass -File .\check-env.ps1
# Output text is English-only to avoid PS 5.1 encoding issues.
# Verdict: NATIVE (all OK) / consider WSL2 (tools fail repeatedly) /
#          REPORT TO TEACHER (hardware below minimum).
# =====================================================================

$ok = 0; $miss = 0

function Test-Tool {
    param([string]$Name, [string]$Command, [string]$VersionArgs, [string]$Hint)
    $found = Get-Command $Command -ErrorAction SilentlyContinue
    if ($found) {
        $ver = ""
        try { $ver = (& $Command $VersionArgs 2>$null | Select-Object -First 1) } catch {}
        Write-Host ("[OK]   {0,-10} {1}" -f $Name, $ver) -ForegroundColor Green
        $script:ok++
        return $true
    } else {
        Write-Host ("[MISS] {0,-10} -> install: {1}" -f $Name, $Hint) -ForegroundColor Red
        $script:miss++
        return $false
    }
}

Write-Host "=== 1. Tools ==="
Test-Tool "Git"    "git"    "--version" "winget install --id Git.Git -e"            | Out-Null
Test-Tool "Node"   "node"   "-v"        "winget install OpenJS.NodeJS.LTS"          | Out-Null
Test-Tool "npm"    "npm"    "-v"        "(comes with Node.js)"                      | Out-Null
Test-Tool "Python" "python" "--version" "winget install Python.Python.3.12"         | Out-Null
Test-Tool "VSCode" "code"   "--version" "winget install Microsoft.VisualStudioCode" | Out-Null
Test-Tool "Ollama" "ollama" "--version" "winget install Ollama.Ollama"              | Out-Null

Write-Host ""
Write-Host "=== 2. Hardware ==="
$memGB = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB, 1)
$freeGB = [math]::Round((Get-PSDrive C).Free / 1GB, 1)
Write-Host ("RAM: {0} GB   (>=16 recommended for qwen3.5:4b; 8 GB -> qwen3.5:2b/0.8b; <8 GB -> report to teacher)" -f $memGB)
Write-Host ("Free disk on C: {0} GB   (>=20 required)" -f $freeGB)

Write-Host ""
Write-Host "=== 3. Environment variables ==="
if ($env:DEEPSEEK_API_KEY) {
    $masked = $env:DEEPSEEK_API_KEY.Substring(0, [Math]::Min(6, $env:DEEPSEEK_API_KEY.Length)) + "****"
    Write-Host ("[OK]   DEEPSEEK_API_KEY is set ({0})" -f $masked) -ForegroundColor Green
} else {
    Write-Host "[MISS] DEEPSEEK_API_KEY not set (Day 2; re-open PowerShell after setting)" -ForegroundColor Yellow
}
if ($env:OLLAMA_CONTEXT_LENGTH) {
    Write-Host ("[OK]   OLLAMA_CONTEXT_LENGTH = {0}" -f $env:OLLAMA_CONTEXT_LENGTH) -ForegroundColor Green
} else {
    Write-Host "[MISS] OLLAMA_CONTEXT_LENGTH not set (Day 2, step 4)" -ForegroundColor Yellow
}

Write-Host ""
Write-Host "=== 4. Network (may take a few seconds) ==="
foreach ($site in @("gitee.com", "api.deepseek.com", "ollama.com")) {
    $r = Test-NetConnection $site -Port 443 -InformationLevel Quiet -WarningAction SilentlyContinue
    if ($r) { Write-Host ("[OK]   {0} reachable" -f $site) -ForegroundColor Green }
    else    { Write-Host ("[FAIL] {0} NOT reachable -> see handbook appendix 7.3 (mirrors)" -f $site) -ForegroundColor Red }
}

Write-Host ""
Write-Host ("Summary: {0} tools OK, {1} missing." -f $ok, $miss)
Write-Host "Verdict guide: all OK -> NATIVE; tools fail twice after retry -> WSL2 path (appendix 7.4);"
Write-Host "RAM/disk below minimum -> report to teacher. Screenshot this output for Day 1 check-in."
