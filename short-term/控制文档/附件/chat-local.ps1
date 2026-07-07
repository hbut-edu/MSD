# =====================================================================
# MSD Course - Call the LOCAL model via OpenAI-compatible protocol
# Usage:
#   .\chat-local.ps1
#   .\chat-local.ps1 -Prompt "Answer with digits only: 1+1=?"
#   .\chat-local.ps1 -Model qwen3:4b
# Requires: Ollama running, model pulled (Module 01 Part 2).
# =====================================================================
param(
    [string]$Prompt = "Reply in one short sentence: what is a unit test?",
    [string]$Model  = "qwen3:8b"
)

$body = @{
    model    = $Model
    messages = @(@{ role = "user"; content = $Prompt })
} | ConvertTo-Json -Depth 5

# UTF-8 bytes so non-ASCII prompts survive PS 5.1 default encoding
$bytes = [System.Text.Encoding]::UTF8.GetBytes($body)

Write-Host ">>> POST http://localhost:11434/v1/chat/completions  (model: $Model)" -ForegroundColor Cyan
$resp = Invoke-RestMethod -Uri "http://localhost:11434/v1/chat/completions" `
    -Method Post -ContentType "application/json; charset=utf-8" -Body $bytes

Write-Host ""
Write-Host "--- assistant message ---" -ForegroundColor Yellow
$resp.choices[0].message.content
Write-Host ""
Write-Host "--- usage (token accounting) ---" -ForegroundColor Yellow
$resp.usage | Format-List
