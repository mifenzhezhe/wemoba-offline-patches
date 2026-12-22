[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $BaseApk,
    [Parameter(Mandatory)][string] $CecilDll,
    [ValidateSet(49, 50, 51, 52, 53, 54, 55)][int] $Version = 55,
    [string] $OutputDirectory = (Join-Path $PSScriptRoot 'out')
)

$ErrorActionPreference = 'Stop'
$base = (Resolve-Path -LiteralPath $BaseApk).Path
$cecil = (Resolve-Path -LiteralPath $CecilDll).Path
$destination = [IO.Directory]::CreateDirectory($OutputDirectory).FullName
$apk = Join-Path $destination "game-adventure-v$Version-unsigned.apk"
if (Test-Path -LiteralPath $apk) {
    throw "Output already exists: $apk. Use a different output directory."
}

$expected = 'DB7DE22096D558EABCBFDC6F9C43016725710BEACEBD7078615A3DBBE569340C'
if ((Get-FileHash -LiteralPath $base -Algorithm SHA256).Hash -ne $expected) {
    throw 'This patch series expects the V43 baseline listed in README.md.'
}

Add-Type -Path $cecil
$working = Join-Path $destination ([Guid]::NewGuid().ToString('N'))
$managed = 'assets/bin/Data/Managed/'
$assembly = $managed + 'Assembly-CSharp.dll'
try {
    [void][IO.Directory]::CreateDirectory($working)
    $source = [IO.Compression.ZipFile]::OpenRead($base)
    try {
        foreach ($entry in $source.Entries) {
            if ($entry.FullName -cmatch '^assets/bin/Data/Managed/[^/]+\.dll$') {
                [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, (Join-Path $working $entry.Name))
            }
        }
    } finally {
        $source.Dispose()
    }

    $resolver = [Mono.Cecil.DefaultAssemblyResolver]::new()
    $resolver.AddSearchDirectory($working)
    $reader = [Mono.Cecil.ReaderParameters]::new()
    $reader.AssemblyResolver = $resolver
    $inputAssembly = Join-Path $working 'Assembly-CSharp.dll'
    try {
        foreach ($step in 49..$Version) {
            $module = [Mono.Cecil.ModuleDefinition]::ReadModule($inputAssembly, $reader)
            try {
                & (Join-Path $PSScriptRoot "patches/v$step.ps1") -game $module
                $inputAssembly = Join-Path $working "v$step.dll"
                $module.Write($inputAssembly)
            } finally {
                $module.Dispose()
            }
        }
    } finally {
        $resolver.Dispose()
    }

    $temporaryApk = Join-Path $working 'unsigned.apk'
    Copy-Item -LiteralPath $base -Destination $temporaryApk
    $output = [IO.Compression.ZipFile]::Open($temporaryApk, 'Update')
    try {
        foreach ($entry in @($output.Entries | Where-Object FullName -clike 'META-INF/*')) {
            $entry.Delete()
        }
        $output.GetEntry($assembly).Delete()
        [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($output, $inputAssembly, $assembly)
    } finally {
        $output.Dispose()
    }
    Move-Item -LiteralPath $temporaryApk -Destination $apk
    Get-Item -LiteralPath $apk
} finally {
    if (Test-Path -LiteralPath $working) {
        $verified = (Resolve-Path -LiteralPath $working).Path
        if ([IO.Path]::GetDirectoryName($verified) -ine $destination -or [IO.Path]::GetFileName($verified) -notmatch '^[a-f0-9]{32}$') {
            throw "Unexpected build directory: $verified"
        }
        Remove-Item -LiteralPath $verified -Recurse
    }
}
