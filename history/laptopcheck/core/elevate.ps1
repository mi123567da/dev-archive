param([Parameter(Mandatory=$true)][string]$Executable,[string]$ArgsBase64='W10=')
$ErrorActionPreference='Stop'
function Quote-Argument([string]$value){return '"'+[Text.RegularExpressions.Regex]::Replace([Text.RegularExpressions.Regex]::Replace($value,'(\\*)"','$1$1\"'),'(\\+)$','$1$1')+'"'}
try{$arguments=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($ArgsBase64))|ConvertFrom-Json; $options=@{FilePath=$Executable;Verb='RunAs';WindowStyle='Hidden';PassThru=$true};if(@($arguments).Count){$options.ArgumentList=@($arguments|ForEach-Object {Quote-Argument ([string]$_)})};$p=Start-Process @options;[Console]::WriteLine($p.Id)}catch{[Console]::Error.WriteLine($_.Exception.Message);exit 1}
