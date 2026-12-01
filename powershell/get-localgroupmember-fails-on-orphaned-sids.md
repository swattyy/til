# Get-LocalGroupMember fails on orphaned SIDs

_2026-12-01_

**Problem:** `Get-LocalGroupMember -Group Administrators` throws `Failed to compare two elements in the array` on some machines. It happens when the group holds a SID that no longer resolves, such as a deleted domain account or a leftover cloud identity.

**Fix:** read the group through ADSI instead, which returns every member, resolved or not.

```powershell
$group = [ADSI]"WinNT://$env:COMPUTERNAME/Administrators,group"
$group.Invoke('Members') | ForEach-Object {
    $path = $_.GetType().InvokeMember('ADsPath', 'GetProperty', $null, $_, $null)
    $path -replace '^WinNT://', ''
}
```

`net localgroup Administrators` also works if you only need names.

**Why it works:** the cmdlet tries to resolve and sort every member, and the sort breaks on the unresolvable entry. The ADSI WinNT provider just lists what is in the group. Orphaned entries show up as raw SIDs (`S-1-5-21-...`), which is exactly what you want to find and remove during a local-admin cleanup.
