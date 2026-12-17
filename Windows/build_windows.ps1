$ErrorActionPreference = "Stop"
Write-Host "==> Building Lumn for Windows (self-contained single-file EXE)..." -ForegroundColor Cyan

if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) {
    Write-Host "ERROR: .NET 8 SDK not found. Install it from https://dotnet.microsoft.com/download/dotnet/8.0" -ForegroundColor Red
    exit 1
}

dotnet publish "$PSScriptRoot\Lumn.csproj" `
    -c Release `
    -r win-x64 `
    --self-contained true `
    -p:PublishSingleFile=true `
    -p:IncludeNativeLibrariesForSelfExtract=true `
    -o "$PSScriptRoot\dist"

Write-Host ""
Write-Host "==> Done! Standalone executable created at:" -ForegroundColor Green
Write-Host "    $PSScriptRoot\dist\Lumn.exe" -ForegroundColor White
