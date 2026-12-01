# Check RDP and NLA from the registry

_2026-12-01_

**Problem:** you need to know which machines accept Remote Desktop, and whether they require Network Level Authentication, without clicking through System Properties on each one.

**Fix:** read the Group Policy values first, and fall back to the local ones when no policy is set.

```powershell
$policy = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services'
$local  = 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server'
$rdpTcp = "$local\WinStations\RDP-Tcp"

function Get-RegValue($Path, $Name) {
    (Get-ItemProperty -Path $Path -Name $Name -ErrorAction SilentlyContinue).$Name
}

$deny = Get-RegValue $policy 'fDenyTSConnections'; $denyFrom = 'Policy'
if ($null -eq $deny) { $deny = Get-RegValue $local 'fDenyTSConnections'; $denyFrom = 'Local' }

$nla = Get-RegValue $policy 'UserAuthentication'; $nlaFrom = 'Policy'
if ($null -eq $nla) { $nla = Get-RegValue $rdpTcp 'UserAuthentication'; $nlaFrom = 'Local' }

[pscustomobject]@{
    RdpEnabled  = $deny -eq 0
    RdpSetBy    = $denyFrom
    NlaRequired = $nla -eq 1
    NlaSetBy    = $nlaFrom
    Port        = Get-RegValue $rdpTcp 'PortNumber'
}
```

Put the whole block inside `Invoke-Command -ComputerName $computers -ScriptBlock { ... }` to sweep many machines at once. Each result comes back with a `PSComputerName` column.

**Why it works:** `fDenyTSConnections = 0` means RDP connections are allowed. `UserAuthentication = 1` means the client must authenticate before a session is created (NLA). The Group Policy settings "Allow users to connect remotely by using Remote Desktop Services" and "Require user authentication for remote connections by using Network Level Authentication" write the same value names under `SOFTWARE\Policies\...\Terminal Services`. When a policy value is present it takes precedence over the local one, so on a machine managed by Group Policy the local value alone can give the wrong answer. When the policy is not configured, the value is absent and the local setting applies.

RDP enabled without NLA is the combination to fix first, because it exposes the logon screen to anyone who can reach the port. Whether they can reach it is up to the firewall: `Get-NetFirewallRule -DisplayGroup 'Remote Desktop' | Where-Object Enabled -eq True` lists the Remote Desktop rules that are turned on. The display group name is localized; `-Group '@FirewallAPI.dll,-28752'` selects the same rules on any language of Windows.
