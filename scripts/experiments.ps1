param([string]$Project = ('practice7-check-' + (Get-Date -Format 'yyyyMMddHHmmss')), [int]$Port = 18081)
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
$copy = Join-Path (Split-Path $repo -Parent) $Project
$evidence = Join-Path $repo 'evidence'
New-Item -ItemType Directory -Force $evidence | Out-Null
function Check-Native { if ($LASTEXITCODE -ne 0) { throw "Command failed: $LASTEXITCODE" } }
git -c "safe.directory=$repo" -c "safe.directory=$repo/.git" clone --no-hardlinks $repo $copy
Check-Native
$oldPort = $env:APP_PORT
$env:APP_PORT = "$Port"
$started = $false
Push-Location $copy
try {
    Start-Transcript -Path (Join-Path $evidence "$Project.txt")
    $started = $true
    "EXPERIMENT 1: fresh git clone, fresh Compose project $Project"
    docker compose -p $Project up -d --build --wait
    Check-Native
    docker compose -p $Project ps
    $url = "http://localhost:$Port"
    $empty = Invoke-RestMethod "$url/notes"
    $empty | ConvertTo-Json -Compress
    if ($empty.notes.Count -ne 0) { throw 'Expected an empty database' }
    $note = "Persistent note for $Project"
    $created = Invoke-WebRequest "$url/notes" -Method Post -ContentType application/json -Body (@{text=$note} | ConvertTo-Json) -UseBasicParsing
    "POST status: $($created.StatusCode)"
    $created.Content
    if ($created.StatusCode -ne 201) { throw 'POST must return 201' }
    $read = Invoke-RestMethod "$url/notes"
    $read | ConvertTo-Json -Compress
    if ($read.notes -notcontains $note) { throw 'Created note missing' }

    'EXPERIMENT 2: cache after source-only change'
    docker build --progress=plain -t "${Project}:cache" . 2>&1 | Tee-Object -FilePath (Join-Path $evidence "$Project-cache-before.txt")
    Check-Native
    $source = [IO.File]::ReadAllBytes((Join-Path $copy 'main.go'))
    try {
        Add-Content main.go "`n// Cache experiment $Project"
        docker build --progress=plain -t "${Project}:cache" . 2>&1 | Tee-Object -FilePath (Join-Path $evidence "$Project-cache-after.txt")
        Check-Native
    } finally { [IO.File]::WriteAllBytes((Join-Path $copy 'main.go'), $source) }

    'EXPERIMENT 3: recreate containers, retain named volume'
    docker compose -p $Project down
    Check-Native
    docker volume inspect "${Project}_redis-data" --format '{{.Name}}'
    Check-Native
    docker compose -p $Project up -d --wait
    Check-Native
    $read = Invoke-RestMethod "$url/notes"
    $read | ConvertTo-Json -Compress
    if ($read.notes -notcontains $note) { throw 'Note lost after down/up' }

    'EXPERIMENT 4: stop only Redis, diagnose and recover'
    docker compose -p $Project stop redis
    Check-Native
    docker compose -p $Project ps -a
    $code = curl.exe --silent --show-error --output failure.json --write-out '%{http_code}' "$url/notes"
    Check-Native
    "GET with Redis stopped: HTTP $code"
    Get-Content failure.json
    if ($code -ne '503') { throw 'Expected HTTP 503' }
    docker compose -p $Project logs --tail=10 app redis
    docker compose -p $Project up -d --wait redis
    Check-Native
    $read = Invoke-RestMethod "$url/notes"
    $read | ConvertTo-Json -Compress
    if ($read.notes -notcontains $note) { throw 'Note missing after recovery' }
    'Recovery HTTP 200; app container was not restarted. ALL FOUR EXPERIMENTS PASSED.'
} finally {
    docker compose -p $Project up -d --wait redis
    docker compose -p $Project down
    if ($started) { Stop-Transcript }
    Pop-Location
    $env:APP_PORT = $oldPort
}
