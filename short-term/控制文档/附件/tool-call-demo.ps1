# =====================================================================
# MSD Course - Tool Calling demo (the mechanism behind ALL agents)
# We give the model a fake function `get_weather` and ask about weather.
# A tool-capable model will NOT answer directly; it returns tool_calls
# asking US to run the function. That request/response loop IS the
# "agent loop" you will watch inside Hermes/OpenCode from Day 3 on.
#
# Usage (online, requires DEEPSEEK_API_KEY set on Day 2):
#   .\tool-call-demo.ps1
# Usage (local Ollama, no key needed - Day 2.4 tool-use benchmark):
#   .\tool-call-demo.ps1 -BaseUrl http://localhost:11434/v1 -Model qwen3.5:4b
# =====================================================================
param(
    [string]$Model      = "deepseek-chat",
    [string]$BaseUrl    = "https://api.deepseek.com/v1",
    [string]$KeyEnvName = "DEEPSEEK_API_KEY"
)

$apiKey = [Environment]::GetEnvironmentVariable($KeyEnvName)
if (-not $apiKey) {
    if ($BaseUrl -match "localhost|127\.0\.0\.1") {
        $apiKey = "ollama-placeholder"   # local endpoints do not validate keys
    } else {
        Write-Host "ERROR: $KeyEnvName not set (Day 2). For local Ollama pass -BaseUrl http://localhost:11434/v1" -ForegroundColor Red
        exit 1
    }
}

$headers = @{ Authorization = "Bearer $apiKey" }
$body = @{
    model    = $Model
    messages = @(@{ role = "user"; content = "What is the weather in Wuhan right now?" })
    tools    = @(
        @{
            type     = "function"
            function = @{
                name        = "get_weather"
                description = "Get the current weather for a city"
                parameters  = @{
                    type       = "object"
                    properties = @{ city = @{ type = "string"; description = "City name in English" } }
                    required   = @("city")
                }
            }
        }
    )
} | ConvertTo-Json -Depth 10
$bytes = [System.Text.Encoding]::UTF8.GetBytes($body)

Write-Host ">>> POST $BaseUrl/chat/completions  with a `tools` array  (model: $Model)" -ForegroundColor Cyan
$resp = Invoke-RestMethod -Uri "$BaseUrl/chat/completions" `
    -Method Post -Headers $headers -ContentType "application/json; charset=utf-8" -Body $bytes

$msg = $resp.choices[0].message
Write-Host ""
if ($msg.tool_calls) {
    Write-Host "--- MODEL DID NOT ANSWER. It requested a tool call: ---" -ForegroundColor Yellow
    $msg.tool_calls | ConvertTo-Json -Depth 10
    Write-Host ""
    Write-Host "An agent framework would now EXECUTE get_weather(city=...) and send the result back."
    Write-Host "SUCCESS for the Day 2.4 benchmark table. Screenshot this JSON for check-in."
} else {
    Write-Host "--- Model answered directly (no tool call): ---" -ForegroundColor Yellow
    $msg.content
    Write-Host "FAILURE for the Day 2.4 benchmark table (count it). If local model: re-pull latest version first (P-16)."
}
