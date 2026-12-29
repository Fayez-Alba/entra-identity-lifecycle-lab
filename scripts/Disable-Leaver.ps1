param([Parameter(Mandatory)][string]$Upn)
$ErrorActionPreference = "Stop"

# 1. Check admin role
$mine = Invoke-MgGraphRequest -Uri "/v1.0/me/memberOf"
$roles = $mine.value | Where-Object { $_.'@odata.type' -eq '#microsoft.graph.directoryRole' } | ForEach-Object { $_.displayName }
if ($roles -notcontains "User Administrator") {
  "STOP: User Administrator is not active."
  return
}

# 2. Show the user and confirm
$user = Get-MgUser -UserId $Upn
$groups = Get-MgUserMemberOfAsGroup -UserId $user.Id -All -Property Id,DisplayName,GroupTypes
"User:   $($user.DisplayName)"
"Groups: $($groups.DisplayName -join ', ')"
$answer = Read-Host "Offboard $($user.DisplayName)? Type YES to continue"
if ($answer -cne "YES") {
  "Cancelled. Nothing was changed."
  return
}

# 3. Disable
Update-MgUser -UserId $user.Id -AccountEnabled:$false
"DONE: account disabled"

# 4. Revoke sessions
Revoke-MgUserSignInSession -UserId $user.Id | Out-Null
"DONE: sessions revoked"

# 5. Reset password
$chars = [char[]]((48..57) + (65..90) + (97..122))
$newPassword = -join ($chars | Get-SecureRandom -Count 24)
Update-MgUser -UserId $user.Id -PasswordProfile @{ Password = $newPassword; ForceChangePasswordNextSignIn = $true }
"DONE: password reset"

# 6. Remove assigned groups, report dynamic ones
foreach ($g in $groups) {
  if ($g.GroupTypes -contains "DynamicMembership") {
    "SKIPPED (dynamic): $($g.DisplayName)"
  } else {
    Remove-MgGroupMemberByRef -GroupId $g.Id -DirectoryObjectId $user.Id
    "REMOVED: $($g.DisplayName)"
  }
}

# 7. Show the final state
Start-Sleep -Seconds 30
$final = Get-MgUser -UserId $user.Id -Property DisplayName,AccountEnabled,LastPasswordChangeDateTime
$left = Get-MgUserMemberOfAsGroup -UserId $user.Id -All -Property DisplayName
"FINAL: $($final.DisplayName) | Enabled: $($final.AccountEnabled) | Password changed: $($final.LastPasswordChangeDateTime)"
"Groups left: $($left.DisplayName -join ', ')"
