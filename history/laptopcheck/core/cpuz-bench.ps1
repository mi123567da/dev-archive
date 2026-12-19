# CPU-Z 2.15 automation, verified against the installed x64 build.
# -bench runs the standard single/multi benchmark, writes quoted CSV, and exits.
# Requires elevation. The parent supervisor must own this helper and its descendants.
[CmdletBinding()]
param(
  [Parameter(Mandatory=$true)][string]$Exe,
  [Parameter(Mandatory=$true)][string]$Output,
  [ValidateRange(10,600)][int]$TimeoutSeconds=180
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$owned=$null
$stage=$null
$started=[DateTimeOffset]::UtcNow
$watch=[Diagnostics.Stopwatch]::StartNew()
try {
  $Exe=[IO.Path]::GetFullPath($Exe)
  $Output=[IO.Path]::GetFullPath($Output)
  $outDir=[IO.Path]::GetDirectoryName($Output)
  [void][IO.Directory]::CreateDirectory($outDir)
  if(-not [IO.File]::Exists($Exe)){throw 'CPU-Z executable does not exist.'}
  $sourceDir=[IO.Path]::GetDirectoryName($Exe)
  $info=[Diagnostics.FileVersionInfo]::GetVersionInfo($Exe)
  # This build's PE version is 2.1.5.0; its UI identifies CPU-Z 2.15.0.x64.
  if($info.FileMajorPart -ne 2 -or $info.FileMinorPart -ne 1 -or $info.FileBuildPart -ne 5){
    throw "CPU-Z version $($info.FileVersion) has not been validated for the benchmark CSV contract."
  }
  $stage=[IO.Path]::Combine([IO.Path]::GetTempPath(),'LaptopCheck-cpuz-'+[Guid]::NewGuid().ToString('N'))
  [void][IO.Directory]::CreateDirectory($stage)
  $stagedExe=[IO.Path]::Combine($stage,[IO.Path]::GetFileName($Exe))
  Copy-Item -LiteralPath $Exe -Destination $stagedExe
  $ini=[IO.Path]::Combine($sourceDir,'cpuz.ini')
  if([IO.File]::Exists($ini)){Copy-Item -LiteralPath $ini -Destination ([IO.Path]::Combine($stage,'cpuz.ini'))}
  foreach($file in @(Get-ChildItem -LiteralPath $sourceDir -File | Where-Object { $_.Extension -in '.dll','.sys' })){
    Copy-Item -LiteralPath $file.FullName -Destination ([IO.Path]::Combine($stage,$file.Name))
  }
  # Do not reuse original application-directory output or alter the user's original INI.
  $si=New-Object Diagnostics.ProcessStartInfo
  $si.FileName=$stagedExe
  $si.Arguments='-bench'
  $si.WorkingDirectory=$stage
  $si.UseShellExecute=$false
  $si.CreateNoWindow=$true
  $started=[DateTimeOffset]::UtcNow
  $watch.Restart()
  $owned=[Diagnostics.Process]::Start($si)
  if(-not $owned){throw 'CPU-Z did not start.'}
  $processId=$owned.Id
  while(-not $owned.HasExited){
    if($watch.Elapsed.TotalSeconds -ge $TimeoutSeconds){throw "CPU-Z benchmark timed out after $TimeoutSeconds seconds."}
    [void]$owned.WaitForExit(100)
  }
  if($owned.ExitCode -ne 0){throw "CPU-Z exited with code $($owned.ExitCode)."}
  $finished=[DateTimeOffset]::UtcNow
  $watch.Stop()
  $raw=@(Get-ChildItem -LiteralPath $stage -Filter '*.txt' -File)
  if($raw.Count -ne 1){throw "CPU-Z did not produce exactly one fresh benchmark CSV (found $($raw.Count))."}
  $text=[IO.File]::ReadAllText($raw[0].FullName)
  if($text -notmatch '^\s*"(?<single>\d+(?:\.\d+)?)","(?<multi>\d+(?:\.\d+)?)"\s*$'){
    throw 'CPU-Z CSV has an unsupported schema; no scores were inferred.'
  }
  $single=[double]::Parse($Matches.single,[Globalization.CultureInfo]::InvariantCulture)
  $multi=[double]::Parse($Matches.multi,[Globalization.CultureInfo]::InvariantCulture)
  if($single -le 0 -or $multi -le 0 -or [double]::IsInfinity($single) -or [double]::IsInfinity($multi)){throw 'CPU-Z report contains invalid scores.'}
  $rawDest=[IO.Path]::Combine($outDir,[IO.Path]::GetFileNameWithoutExtension($Output)+'.cpuz-raw.txt')
  Copy-Item -LiteralPath $raw[0].FullName -Destination $rawDest
  function Hash-File([string]$file){$s=[IO.File]::OpenRead($file);$h=[Security.Cryptography.SHA256]::Create();try{return [BitConverter]::ToString($h.ComputeHash($s)).Replace('-','')}finally{$s.Dispose();$h.Dispose()}}
  $sourceHash=Hash-File $Exe
  $rawHash=Hash-File $rawDest
  $result=[ordered]@{
    single=$single;multi=$multi;startedAt=$started.ToString('o');finishedAt=$finished.ToString('o')
    durationSeconds=[Math]::Round($watch.Elapsed.TotalSeconds,3)
    benchmarkVersion='17.01.64';toolVersion='2.15.0';executableFileVersion=$info.FileVersion
    phaseTiming=[ordered]@{singleSeconds=$null;multiSeconds=$null;reason='CPU-Z benchmark CSV does not expose per-phase timestamps.'}
    completionEvidence=[ordered]@{
      method='cpuz-cli-benchmark-csv';processId=$processId;freshProcess=$true;exitCode=0
      freshDirectory=$stage;rawReport=$rawDest;rawReportSha256=$rawHash;executableSha256=$sourceHash
      columns=@('single','multi');rawValue=$text.Trim();timingScope='CPU-Z process runtime including startup and export'
      benchmarkVersionSource='Bench tab Version 17.01.64 observed on the validated CPU-Z 2.15 x64 build'
    }
  }
  $json=$result | ConvertTo-Json -Depth 8
  [IO.File]::WriteAllText($Output,$json,(New-Object Text.UTF8Encoding($false)))
  Write-Output $json
} catch {
  $failure=[ordered]@{error=$_.Exception.Message;startedAt=$started.ToString('o');finishedAt=[DateTimeOffset]::UtcNow.ToString('o');rawDirectory=$stage}
  if($Output){[IO.File]::WriteAllText($Output,($failure|ConvertTo-Json -Depth 4),(New-Object Text.UTF8Encoding($false)))}
  [Console]::Error.WriteLine($_.Exception.Message)
  exit 1
} finally {
  if($owned){
    if(-not $owned.HasExited){try{$owned.Kill();[void]$owned.WaitForExit(5000)}catch{[Console]::Error.WriteLine('CPU-Z own-process cleanup failed: '+$_.Exception.Message)}}
    $owned.Dispose()
  }
  # Preserve staging for failure diagnosis and exact invocation provenance.
}
