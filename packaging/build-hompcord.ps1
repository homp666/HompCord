param([string]$WixBin = "$env:WIX\bin", [string]$CargoConfig)
$ErrorActionPreference = 'Stop'
Push-Location (Split-Path $PSScriptRoot -Parent)
try {
    # Windows PowerShell treats redirected Cargo progress on stderr as errors.
    # Use Cargo's exit codes for both steps.
    $ErrorActionPreference = 'Continue'
    $options = @()
    if ($CargoConfig) { $options = @('--config', $CargoConfig) }
    cargo @options build -p hompcord --release --locked
    if ($LASTEXITCODE) { throw 'Failed to compile HompCord.' }
    cargo @options test -p hompcord -p discord -p homp_plugins --release --locked --no-fail-fast
    if ($LASTEXITCODE) { throw 'Client or plugin tests failed.' }
    $ErrorActionPreference = 'Stop'
    if (!$env:CARGO_TARGET_DIR) { $env:CARGO_TARGET_DIR = 'target' }
    $client = Join-Path $env:CARGO_TARGET_DIR 'release\hompcord.exe'
    if (!(Test-Path -LiteralPath $client)) { throw 'Build the client first.' }
    $info = (Get-Item -LiteralPath $client).VersionInfo
    if ($info.ProductName -ne 'HompCord' -or $info.CompanyName -ne 'homp' -or $info.OriginalFilename -ne 'HompCord.exe') {
        throw 'Unexpected Windows version information. Check the resources before packaging.'
    }
    New-Item -ItemType Directory -Force -Path dist | Out-Null
    Copy-Item -LiteralPath $client -Destination dist\HompCord.exe -Force
    node packaging/normalize-paths.cjs
    if ($LASTEXITCODE) { throw 'Failed to normalize build paths.' }
    Copy-Item -LiteralPath LICENSE,THIRD_PARTY_NOTICES.md,README.md,crates\voice\LICENSE-MIT,crates\voice\LICENSE-APACHE -Destination dist -Force
    Copy-Item -LiteralPath crates\voice\NOTICE.md -Destination dist\VOICE-NOTICES.md -Force
    $bundle = 'HompCord.exe','LICENSE','THIRD_PARTY_NOTICES.md','README.md','LICENSE-MIT','LICENSE-APACHE','VOICE-NOTICES.md'
    $bundle = $bundle | ForEach-Object { Join-Path dist $_ }
    $version = ((Select-String -Path Cargo.toml -Pattern '^version = "([0-9.]+)"' | Select-Object -First 1).Matches[0].Groups[1].Value)
    $obj = Join-Path $env:CARGO_TARGET_DIR 'HompCord.wixobj'
    & "$WixBin\candle.exe" -nologo -arch x64 "-dBuildVersion=$version" -out $obj packaging\HompCord.wxs
    if ($LASTEXITCODE) { throw 'Failed to compile installer.' }
    & "$WixBin\light.exe" -nologo -sval -spdb -out dist\HompCord-Setup.msi $obj
    if ($LASTEXITCODE) { throw 'Failed to link installer.' }
    Compress-Archive -LiteralPath $bundle -DestinationPath dist\HompCord-Portable.zip -Force
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [IO.Compression.ZipFile]::OpenRead((Resolve-Path dist\HompCord-Portable.zip).Path)
    try {
        if ($zip.Entries.Count -ne $bundle.Count) { throw 'Unexpected portable archive content.' }
        foreach ($file in $bundle) {
            $entry = $zip.GetEntry((Split-Path $file -Leaf))
            if (!$entry) { throw "Missing $file in portable archive." }
            $stream = $entry.Open()
            try {
                if ((Get-FileHash -InputStream $stream).Hash -ne (Get-FileHash -LiteralPath $file).Hash) {
                    throw "Portable archive mismatch for $file."
                }
            } finally { $stream.Dispose() }
        }
    } finally { $zip.Dispose() }
    $checksums = Get-FileHash -LiteralPath dist\HompCord.exe,dist\HompCord-Setup.msi,dist\HompCord-Portable.zip
    $checksums | ForEach-Object { $_.Hash.ToLower() + '  ' + (Split-Path $_.Path -Leaf) } | Set-Content -Encoding ascii -LiteralPath dist\SHA256SUMS.txt
    Get-Content dist\SHA256SUMS.txt
} finally {
    Pop-Location
}
