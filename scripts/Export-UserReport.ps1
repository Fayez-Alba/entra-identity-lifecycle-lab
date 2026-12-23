# Exports users with department, manager and group memberships to CSV.
# Requires: Connect-MgGraph with User.Read.All, GroupMember.Read.All
param([string]$OutPath = "./users-report.csv")
Get-MgUser -All -Property Id,DisplayName,UserPrincipalName,Department,JobTitle |
  Where-Object Department |
  ForEach-Object {
    $m = Get-MgUserManager -UserId $_.Id -ErrorAction SilentlyContinue
    $g = (Get-MgUserMemberOf -UserId $_.Id | ForEach-Object { $_.AdditionalProperties.displayName }) -join ";"
    [pscustomobject]@{
      Name       = $_.DisplayName
      UPN        = $_.UserPrincipalName
      Department = $_.Department
      JobTitle   = $_.JobTitle
      Manager    = $m.AdditionalProperties.displayName
      Groups     = $g
    }
  } | Export-Csv $OutPath
Write-Host "Report saved to $OutPath"