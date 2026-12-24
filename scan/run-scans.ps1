<#
.SYNOPSIS
  Runs the lab's security scanners against the insecure and secure variants and saves reports.

.DESCRIPTION
  Uses whichever scanners are installed (checkov, trivy, hadolint, gitleaks). Missing tools are skipped
  with a message. Reports go to scan/reports/<timestamp>/.
  The insecure variant is EXPECTED to produce findings; the script only fails (exit 1) when the
  secure variant has findings.

.EXAMPLE
  pwsh scan/run-scans.ps1
#>
$ErrorActionPreference = 'Continue'
$root    = Split-Path -Parent $PSScriptRoot
$stamp   = Get-Date -Format 'yyyyMMdd-HHmmss'
$outDir  = Join-Path $PSScriptRoot "reports/$stamp"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$secureFailed = $false

function Test-Tool([string]$name) {
    if (Get-Command $name -ErrorAction SilentlyContinue) { return $true }
    Write-Host "[skip] $name is not installed" -ForegroundColor Yellow
    return $false
}

function Invoke-Scan([string]$label, [string]$variant, [scriptblock]$cmd) {
    $file = Join-Path $outDir "$label-$variant.txt"
    Write-Host "[run ] $label ($variant)"
    & $cmd *> $file
    $code = $LASTEXITCODE
    Write-Host "       exit=$code -> $file"
    if ($variant -eq 'secure' -and $code -ne 0) { $script:secureFailed = $true }
}

foreach ($variant in 'insecure', 'secure') {
    $tf  = Join-Path $root "terraform/$variant"
    $dfc = Join-Path $root "docker/Dockerfile.$variant"

    if (Test-Tool 'checkov') {
        Invoke-Scan 'checkov-terraform' $variant { checkov -d $tf --framework terraform --compact --quiet }
        Invoke-Scan 'checkov-dockerfile' $variant { checkov -f $dfc --framework dockerfile --compact --quiet }
    }
    if (Test-Tool 'trivy') {
        Invoke-Scan 'trivy-config' $variant { trivy config --exit-code 1 --severity HIGH,CRITICAL $tf }
        Invoke-Scan 'trivy-dockerfile' $variant { trivy config --exit-code 1 --severity HIGH,CRITICAL $dfc }
    }
    if (Test-Tool 'hadolint') {
        Invoke-Scan 'hadolint' $variant { hadolint $dfc }
    }
}

if (Test-Tool 'gitleaks') {
    # Secrets scan of the working tree. The insecure files contain a fake, lab-only password on purpose.
    Invoke-Scan 'gitleaks' 'all' { gitleaks dir $root --no-banner --redact }
}

# Image scans need Docker and built images (terraform apply first).
if ((Test-Tool 'trivy') -and (Get-Command docker -ErrorAction SilentlyContinue)) {
    foreach ($img in 'santa-workshop-api:insecure', 'santa-workshop-api:secure') {
        docker image inspect $img *> $null
        if ($LASTEXITCODE -eq 0) {
            $variant = $img.Split(':')[1]
            Invoke-Scan 'trivy-image' $variant { trivy image --exit-code 1 --severity HIGH,CRITICAL --ignore-unfixed $img }
        } else {
            Write-Host "[skip] image $img not built yet" -ForegroundColor Yellow
        }
    }
}

Write-Host ""
Write-Host "Reports: $outDir"
if ($secureFailed) {
    Write-Host "Secure variant has findings - review the reports above." -ForegroundColor Red
    exit 1
}
Write-Host "Secure variant passed every scanner that ran." -ForegroundColor Green
