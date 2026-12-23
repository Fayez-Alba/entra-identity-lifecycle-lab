# Sets managers for lab users via Microsoft Graph.
# Requires: Connect-MgGraph with User.ReadWrite.All
$tenant = "<tenant>.onmicrosoft.com"
$pairs = @(
  @{ User = "jodystevan@$tenant"; Manager = "ashleynas@$tenant" },
  @{ User = "johnblack@$tenant"; Manager = "astonlee@$tenant" },
  @{ User = "laryboston@$tenant"; Manager = "brintmartin@$tenant" }
)
foreach ($p in $pairs) {
  Set-MgUserManagerByRef -UserId $p.User -BodyParameter @{ "@odata.id" = "https://graph.microsoft.com/v1.0/users/$($p.Manager)" }
  Write-Host "Set $($p.Manager) as manager of $($p.User)"
}