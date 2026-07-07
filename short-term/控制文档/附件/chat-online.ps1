# =====================================================================
# MSD Course - Call the ONLINE API via OpenAI-compatible protocol
# Usage:
#   .\chat-online.ps1
#   .\chat-online.ps1 -Prompt "Explain TDD in 20 words."
# Requires: DEEPSEEK_API_KEY environment variable (Day 2).
# Switch provider by overriding -BaseUrl/-Model/-KeyEnvName, e.g. Kimi:
#   .\chat-online.ps1 -BaseUrl https://api.moonshot.cn/v1 -Model <model> -KeyEnvName MOONSHOT_API_KEY
# =====================================================================
param(
    [string]$Prompt     = "Explain TDD in 20 words.",
    [string]$Model      = "deepseek-chat",
    [string]$BaseUrl    = "https://api.deepseek.com/v1",
    [string]$KeyEnvName = "DEEPSEEK_API_KEY"
)

$apiKey = [Environment]::GetEnvironmentVariable($KeyEnvName)
if (-not $apiKey) {
    Write-Host "ERROR: environment variable $KeyEnvName is not set." -ForegroundColor Red
    Write-Host "Set it (Day 2), then OPEN A NEW PowerShell window and retry."
    exit 1
}

$headers = @{ Authorization = "Bearer $apiKey" }
$body = @{
    model    = $Model
    messages = @(@{ role = "user"; content = $Prompt })
} | ConvertTo-Json -Depth 5
$bytes = [System.Text.Encoding]::UTF8.GetBytes($body)

Write-Host ">>> POST $BaseUrl/chat/completions  (model: $Model)" -ForegroundColor Cyan
try {
    $resp = Invoke-RestMethod -Uri "$BaseUrl/chat/completions" `
        -Method Post -Headers $headers -ContentType "application/json; charset=utf-8" -Body $bytes
} catch {
    Write-Host "REQUEST FAILED:" -ForegroundColor Red
    Write-Host $_.Exception.Message
    Write-Host "401 -> wrong/expired key;  402/403 -> no balance;  timeout -> network (handbook appendix 7.3)."
    exit 1
}

Write-Host ""
Write-Host "--- assistant message ---" -ForegroundColor Yellow
$resp.choices[0].message.content
Write-Host ""
Write-Host "--- usage (THIS is what you pay for) ---" -ForegroundColor Yellow
$resp.usage | Format-List
