#requires -Version 5.1
<#
  Faster adb transfers than plain `adb push` / `adb pull`.

  Why the defaults are slow:
    * `adb pull <dir>` walks the tree and issues one protocol round trip per
      file, so many small files are dominated by latency, not bandwidth;
    * `adb shell dd` without `iflag=fullblock bs=4M` issues 512-byte reads;
    * `adb pull /dev/block/...` cannot work (adb only transfers regular files).

  This script uses streaming instead:
    * directory pull : adb exec-out "tar cf - -C /path ." > file.tar
    * directory push : tar cf - . | adb exec-in "tar xf - -C /dest"
    * block device   : adb exec-out "dd if=<dev> bs=4M iflag=fullblock count=N" > file.img

  Examples:
    .\adb-fast-io.ps1 -Mode bench
    .\adb-fast-io.ps1 -Mode pull-dir  -Remote /private/var/log -Local E:\...\logs.tar
    .\adb-fast-io.ps1 -Mode push-dir  -Local E:\...\Applications -Remote /Applications
    .\adb-fast-io.ps1 -Mode pull-dev  -Remote /dev/block/by-name/userdata -Local E:\...\userdata.img -Count 4096
#>
param(
    [Parameter(Mandatory = $true)][ValidateSet('bench', 'pull-dir', 'push-dir', 'pull-dev')][string]$Mode,
    [string]$Remote,
    [string]$Local,
    [string]$Adb = 'E:\default-workspace\tools\platform-tools\adb.exe',
    [int]$Count = 0
)

$ErrorActionPreference = 'Stop'

function Assert-Adb {
    $out = & $Adb devices 2>&1 | Out-String
    if ($out -notmatch "\tdevice\b") { throw "no adb device:`n$out" }
}

function Invoke-Bench {
    # Measure the two paths that matter: single-file pull vs tar stream pull.
    $tmp = Join-Path $env:TEMP ('adb-bench-' + (Get-Date -Format 'HHmmss'))
    New-Item -ItemType Directory -Force -Path $tmp | Out-Null
    try {
        & $Adb shell "dd if=/dev/zero of=/data/local/tmp/adb-bench.bin bs=4M count=64 2>/dev/null; ls -l /data/local/tmp/adb-bench.bin" | Out-String
        $w = [Diagnostics.Stopwatch]::StartNew()
        & $Adb pull /data/local/tmp/adb-bench.bin (Join-Path $tmp 'pull.bin') 2>&1 | Out-Null
        $w.Stop()
        $mb = (Get-Item (Join-Path $tmp 'pull.bin')).Length / 1MB
        "[pull] {0:N1} MiB in {1:N2} s = {2:N1} MiB/s" -f $mb, $w.Elapsed.TotalSeconds, ($mb / $w.Elapsed.TotalSeconds)

        $stream = Join-Path $tmp 'stream.bin'
        $w = [Diagnostics.Stopwatch]::StartNew()
        & cmd /c "`"$Adb`" exec-out `"cat /data/local/tmp/adb-bench.bin`" > `"$stream`"" 2>&1 | Out-Null
        $w.Stop()
        $mb = (Get-Item $stream).Length / 1MB
        "[exec-out cat] {0:N1} MiB in {1:N2} s = {2:N1} MiB/s" -f $mb, $w.Elapsed.TotalSeconds, ($mb / $w.Elapsed.TotalSeconds)
    }
    finally {
        & $Adb shell "rm -f /data/local/tmp/adb-bench.bin" | Out-Null
        Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Assert-Adb
switch ($Mode) {
    'bench' { Invoke-Bench }
    'pull-dir' {
        if (-not $Remote -or -not $Local) { throw 'pull-dir needs -Remote and -Local' }
        $w = [Diagnostics.Stopwatch]::StartNew()
        & cmd /c "`"$Adb`" exec-out `"tar cf - -C $Remote .`" > `"$Local`""
        $w.Stop()
        "pull-dir {0} -> {1} ({2:N1} MiB, {3:N1} s)" -f $Remote, $Local, ((Get-Item $Local).Length / 1MB), $w.Elapsed.TotalSeconds
    }
    'push-dir' {
        if (-not $Remote -or -not $Local) { throw 'push-dir needs -Remote and -Local' }
        $stage = Join-Path (Split-Path -Parent $Local) 'adb-push.tar'
        & tar -cf $stage -C $Local .
        $w = [Diagnostics.Stopwatch]::StartNew()
        & cmd /c "type `"$stage`" | `"$Adb`" exec-in `"tar xf - -C $Remote`""
        $w.Stop()
        Remove-Item $stage -Force -ErrorAction SilentlyContinue
        "push-dir {0} -> {1} ({2:N1} s)" -f $Local, $Remote, $w.Elapsed.TotalSeconds
    }
    'pull-dev' {
        if (-not $Remote -or -not $Local) { throw 'pull-dev needs -Remote and -Local' }
        $countArg = if ($Count -gt 0) { "count=$Count " } else { '' }
        $w = [Diagnostics.Stopwatch]::StartNew()
        & cmd /c "`"$Adb`" exec-out `"dd if=$Remote bs=4M iflag=fullblock ${countArg}2>/dev/null`" > `"$Local`""
        $w.Stop()
        "pull-dev {0} -> {1} ({2:N1} MiB, {3:N2} s, {4:N1} MiB/s)" -f $Remote, $Local,
            ((Get-Item $Local).Length / 1MB), $w.Elapsed.TotalSeconds,
            (((Get-Item $Local).Length / 1MB) / $w.Elapsed.TotalSeconds)
    }
}
