<#
.SYNOPSIS
    Deploys ClosetMind .NET 10 API to Google Cloud Run using local dotnet user-secrets.
.DESCRIPTION
    Reads secrets from local `dotnet user-secrets` (never stored in Git), writes a temporary
    UTF-8 (no BOM) YAML env-vars file in %TEMP%, runs `gcloud run deploy`, deletes the temp
    file in a `finally` block, and runs basic /health + auth smoke checks.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string]$ProjectId,

    [string]$ServiceName = "closetmind-api",

    [string]$Region = "asia-southeast1",

    [switch]$AllowWithoutModal,

    [switch]$ProductionCorsOnly,

    [switch]$EnableApis,

    [switch]$DryRun
)

$ErrorActionPreference = "Stop"

function Resolve-GcloudPath {
    $cmd = Get-Command "gcloud" -ErrorAction SilentlyContinue
    if ($cmd) {
        return $cmd.Source
    }

    $candidates = @(
        (Join-Path $env:LOCALAPPDATA "Google\Cloud SDK\google-cloud-sdk\bin\gcloud.cmd"),
        "C:\Program Files (x86)\Google\Cloud SDK\google-cloud-sdk\bin\gcloud.cmd",
        "C:\Program Files\Google\Cloud SDK\google-cloud-sdk\bin\gcloud.cmd"
    )
    foreach ($candidate in $candidates) {
        if (-not [string]::IsNullOrWhiteSpace($candidate) -and (Test-Path $candidate)) {
            return $candidate
        }
    }

    throw "Khong tim thay gcloud CLI. Hay cai Google.CloudSDK (winget install -e --id Google.CloudSDK) va mo lai PowerShell."
}

$gcloud = Resolve-GcloudPath
$repoRoot = Split-Path -Parent $PSScriptRoot
$apiProject = Join-Path $repoRoot "src\ClosetMind.Api\ClosetMind.Api.csproj"

if (-not (Test-Path $apiProject)) {
    throw "Khong tim thay project API tai: $apiProject"
}

$rawSecrets = & dotnet user-secrets list --project $apiProject
if ($LASTEXITCODE -ne 0) {
    throw "Khong doc duoc dotnet user-secrets cho $apiProject"
}

$secrets = @{}
foreach ($line in $rawSecrets) {
    if ($line -match '^([^=]+?)\s*=\s*(.*)$') {
        $secrets[$matches[1].Trim()] = $matches[2].Trim()
    }
}

$envMap = [ordered]@{
    "Auth__Enabled"               = "true"
    "Auth__FirebaseProjectId"     = $secrets["Auth:FirebaseProjectId"]
    "ConfirmationToken__Secret"   = $secrets["ConfirmationToken:Secret"]
    "Groq__ApiKey"                = $secrets["Groq:ApiKey"]
    "Gemini__ApiKey"              = $secrets["Gemini:ApiKey"]
    "Cloudinary__CloudName"       = $secrets["Cloudinary:CloudName"]
    "Cloudinary__ApiKey"          = $secrets["Cloudinary:ApiKey"]
    "Cloudinary__ApiSecret"       = $secrets["Cloudinary:ApiSecret"]
    "Cors__AllowedOrigins__0"     = "https://closetmind-9980c.web.app"
    "Cors__AllowedOrigins__1"     = "https://closetmind-9980c.firebaseapp.com"
}

if (-not $ProductionCorsOnly) {
    $envMap["Cors__AllowedOrigins__2"] = "http://localhost:5173"
}

$adminKeys = $secrets.Keys | Where-Object {
    $_ -like "Admin:AllowedEmails:*" -or $_ -like "Admin:AllowedUids:*"
} | Sort-Object

$hasAdminEntry = $false
foreach ($k in $adminKeys) {
    $val = $secrets[$k]
    if (-not [string]::IsNullOrWhiteSpace($val)) {
        $envKey = $k.Replace(":", "__")
        $envMap[$envKey] = $val
        $hasAdminEntry = $true
    }
}

if ($secrets.ContainsKey("Modal:EndpointUrl") -and -not [string]::IsNullOrWhiteSpace($secrets["Modal:EndpointUrl"])) {
    $envMap["Modal__EndpointUrl"] = $secrets["Modal:EndpointUrl"]
}
if ($secrets.ContainsKey("Modal:Secret") -and -not [string]::IsNullOrWhiteSpace($secrets["Modal:Secret"])) {
    $envMap["Modal__Secret"] = $secrets["Modal:Secret"]
}

$optionalMap = [ordered]@{
    "Fashn:Token"             = "Fashn__Token"
    "Fal:ApiKey"              = "Fal__ApiKey"
    "OmniTry:EndpointUrl"     = "OmniTry__EndpointUrl"
    "OmniTry:Secret"          = "OmniTry__Secret"
    "Cloudinary:UploadPreset" = "Cloudinary__UploadPreset"
}
foreach ($secretKey in $optionalMap.Keys) {
    if ($secrets.ContainsKey($secretKey) -and -not [string]::IsNullOrWhiteSpace($secrets[$secretKey])) {
        $envMap[$optionalMap[$secretKey]] = $secrets[$secretKey]
    }
}

$requiredKeys = @(
    "Auth__FirebaseProjectId",
    "ConfirmationToken__Secret",
    "Groq__ApiKey",
    "Gemini__ApiKey",
    "Cloudinary__CloudName",
    "Cloudinary__ApiKey",
    "Cloudinary__ApiSecret"
)

$missing = @()
foreach ($rk in $requiredKeys) {
    if ([string]::IsNullOrWhiteSpace($envMap[$rk])) {
        $missing += $rk
    }
}
if ($missing.Count -gt 0) {
    throw "Thieu user-secrets bat buoc cho: $($missing -join ', ')"
}

$tokenBytes = [System.Text.Encoding]::UTF8.GetByteCount($envMap["ConfirmationToken__Secret"])
if ($tokenBytes -lt 32) {
    throw "ConfirmationToken:Secret phai co it nhat 32 byte UTF-8 (hien tai: $tokenBytes byte)."
}

if (-not $hasAdminEntry) {
    throw "Chua cau hinh Admin:AllowedEmails:0 hoac Admin:AllowedUids:0 trong user-secrets (se bi khoa 403 fail-closed)."
}

if (-not $AllowWithoutModal) {
    $modalUrl = $envMap["Modal__EndpointUrl"]
    $modalSecret = $envMap["Modal__Secret"]
    if ([string]::IsNullOrWhiteSpace($modalUrl) -or [string]::IsNullOrWhiteSpace($modalSecret)) {
        throw "Thieu Modal:EndpointUrl hoac Modal:Secret trong user-secrets. Hay deploy Modal truoc hoac truyen -AllowWithoutModal."
    }
    $parsedUri = $null
    if (-not [Uri]::TryCreate($modalUrl, [UriKind]::Absolute, [ref]$parsedUri) -or $parsedUri.Scheme -ne "https") {
        throw "Modal:EndpointUrl phai la URL https:// hop le."
    }
}

$corsOrigins = $envMap.Keys | Where-Object { $_ -like "Cors__AllowedOrigins__*" } | ForEach-Object { $envMap[$_] }

Write-Host "=== ClosetMind Cloud Run Deploy Summary ==="
Write-Host "gcloud      : $gcloud"
Write-Host "ProjectId   : $ProjectId"
Write-Host "ServiceName : $ServiceName"
Write-Host "Region      : $Region"
Write-Host "CORS        : $($corsOrigins -join ', ')"
Write-Host "Env Keys    : $($envMap.Keys -join ', ')"

if ($DryRun) {
    Write-Host "DryRun passed. No cloud changes were made."
    return
}

if ($EnableApis) {
    Write-Host "Enabling required GCP APIs on $ProjectId..."
    & $gcloud services enable run.googleapis.com cloudbuild.googleapis.com artifactregistry.googleapis.com --project $ProjectId
    if ($LASTEXITCODE -ne 0) {
        throw "Bat API GCP that bai (exit code $LASTEXITCODE)."
    }
}

$tmpYaml = Join-Path $env:TEMP ("closetmind-cloudrun-env-" + [Guid]::NewGuid().ToString("N") + ".yaml")
try {
    $yamlLines = New-Object System.Collections.Generic.List[string]
    foreach ($k in $envMap.Keys) {
        $escaped = ([string]$envMap[$k]).Replace("'", "''")
        $yamlLines.Add("${k}: '$escaped'")
    }
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllLines($tmpYaml, $yamlLines.ToArray(), $utf8NoBom)

    Write-Host "Deploying $ServiceName to Cloud Run ($Region)..."
    & $gcloud run deploy $ServiceName `
        --project $ProjectId `
        --source $repoRoot `
        --region $Region `
        --allow-unauthenticated `
        --cpu 1 `
        --memory 512Mi `
        --min-instances 0 `
        --max-instances 2 `
        --concurrency 20 `
        --timeout 300 `
        --env-vars-file $tmpYaml

    if ($LASTEXITCODE -ne 0) {
        throw "gcloud run deploy that bai (exit code $LASTEXITCODE)."
    }
}
finally {
    if (Test-Path $tmpYaml) {
        Remove-Item $tmpYaml -Force
    }
}

$serviceUrl = (& $gcloud run services describe $ServiceName --project $ProjectId --region $Region --format="value(status.url)")
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($serviceUrl)) {
    throw "Deploy xong nhung khong doc duoc URL Cloud Run."
}
$serviceUrl = $serviceUrl.Trim()
Write-Host "Live URL    : $serviceUrl"

Write-Host "Running post-deploy smoke checks..."
$health = Invoke-RestMethod -Uri "$serviceUrl/health" -Method Get -TimeoutSec 20
if ($health.status -ne "ok") {
    throw "Smoke check /health that bai: $($health | ConvertTo-Json -Compress)"
}
Write-Host "PASS GET /health -> 200 ok"

$adminStatus = $null
try {
    Invoke-WebRequest -Uri "$serviceUrl/api/admin/overview" -Method Get -TimeoutSec 20 -UseBasicParsing | Out-Null
    $adminStatus = 200
}
catch {
    if ($_.Exception.Response) {
        $adminStatus = [int]$_.Exception.Response.StatusCode
    }
}
if ($adminStatus -ne 401) {
    throw "Smoke check /api/admin/overview khong tra 401 khi thieu token (nhan: $adminStatus)."
}
Write-Host "PASS GET /api/admin/overview (no token) -> 401 Unauthorized"
