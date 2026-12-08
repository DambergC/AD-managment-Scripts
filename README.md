# AD management scripts

## Create-ADgroupAndGPO.ps1

Creates one global AD security group and one GPO per computer. Each GPO adds
its AD group to a local group using Group Policy Preferences, links to the
computer's immediate OU, and is security-filtered to that computer. The
script searches the specified server OU recursively and excludes domain
controllers. It uses the domain's PDC emulator for AD, GPO and SYSVOL changes.

### Requirements

- Windows PowerShell 5.1 or later with the ActiveDirectory and GroupPolicy
  modules (RSAT).
- Permissions to read the relevant OUs and create groups, create and link
  GPOs, change their security filtering, and write to SYSVOL.
- Run in the target AD domain. Review the plan with `-WhatIf` before applying.

### WPF graphical interface

On Windows, start the separate launcher in an STA session:

```powershell
powershell.exe -STA -File .\Create-ADgroupAndGPO-GUI.ps1
```

Keep the GUI script, `ADGroupGpo.Configuration.ps1`,
`ADGroupGpo.OuPicker.ps1` and `ADGroupGpo.Results.ps1` next to
`Create-ADgroupAndGPO.ps1`. The same RSAT
modules and AD permissions are required. Enter the single-OU parameters on the
first tab, or select an existing JSON/XML jobs file on the second tab to see a
summary of its jobs.
The transcript path can be changed or cleared to disable it.

Use **Create / edit jobs** to create a configuration, open one, or edit the
selected file. Add or remove rows for jobs and use **Save** or **Save as** to
write JSON or XML. Blank optional fields use the defaults below. Saving selects
the file on the JSON/XML tab; switch to that tab to run it. Unsaved editor
changes are not run. Saving rewrites the file, so original formatting and XML
comments are not preserved. The editor warns before discarding changes or
overwriting an opened file changed externally.

The local-group fields on the Single OU and job-editor tabs provide editable
dropdowns of common Windows Server groups. Select a suggestion or type another
name; in the editor, activate the local-group cell to show the dropdown. A
blank editor value defaults to Administrators.

**Important:** Only Administrators, Remote Desktop Users and Users are
identified by well-known SID. Other suggested and custom names are matched
literally and created if missing. For localized servers, type the actual
local group name or a separate group may be created instead.

Use **Browse OUs** on the Single OU tab to select a computer or group OU from
the current domain's tree. In the job editor, select a row and use **Choose
computer OU** or **Choose group OU** to fill that row. The picker reads OUs
from the current domain's PDC emulator using your current credentials; it
requires AD connectivity and permission to read the directory. Only OU nodes
are selectable, and the selected distinguished name is inserted into the
field. You can still type a DN or GUID manually. Save the job file before
running it; canceling the picker leaves the field unchanged.

Select **Preview (WhatIf)** to inspect the proposed actions without changes,
then **Apply changes** and confirm to run them. The backend runs in a separate
PowerShell process; the result appears when it finishes. Wait for the operation
to finish before closing the window. Existing-object and repair limitations
are the same as for the command-line script.

The result table wraps messages to fit the window and shows preview, warning
and error rows. The GUI translates the script's messages to English; errors
from Windows or AD modules retain their original language. A long result list
may require vertical scrolling. The command-line script and transcript are
unchanged.

### Single OU

```powershell
.\Create-ADgroupAndGPO.ps1 `
  -ServerOU 'OU=Servers,DC=corp,DC=example,DC=com' `
  -GroupOU 'OU=AdminGroups,DC=corp,DC=example,DC=com' -WhatIf
```

Remove `-WhatIf` to make changes. `ServerOU` and `GroupOU` accept an OU
distinguished name or GUID. Optional `-LocalGroup`, `-GroupNameTemplate`,
and `-GpoNameTemplate` override the defaults described below.

### Multiple OUs or settings

Copy and edit [examples/jobs.json](examples/jobs.json) or
[examples/jobs.xml](examples/jobs.xml); use one `Job` per combination of
source OU, destination group OU and local group. The examples describe the
same two jobs. Run either format:

```powershell
.\Create-ADgroupAndGPO.ps1 -ConfigFile .\examples\jobs.json -WhatIf
.\Create-ADgroupAndGPO.ps1 -ConfigFile .\examples\jobs.xml -WhatIf
```

Remove `-WhatIf` to apply the selected file. JSON must have a top-level
`Jobs` array; XML uses a `Configuration` root with `Job` children and
plain-text field elements. All field values must be non-empty strings.
`ConfigFile` cannot be combined with the individual job parameters.

| Field | Description | Default |
| --- | --- | --- |
| `ServerOU` | Source OU DN or GUID, including nested OUs | Required |
| `GroupOU` | OU DN or GUID for new security groups | Required |
| `LocalGroup` | Local group to receive the AD group | `Administrators` |
| `GroupNameTemplate` | AD group name template | `SEC-{OUPath}{ServerName}-Admin` |
| `GpoNameTemplate` | GPO name template | `LocalAdmin-{OUPath}{ServerName}` |
| `RepairServer` | Process only this computer in this job | Not set |

Both templates must contain `{ServerName}` and may contain `{OUPath}`, the
sanitized nested OU names relative to `ServerOU`, followed by a hyphen when
nonempty. Choose distinct templates when jobs overlap or target multiple local
groups on the same computers: duplicate generated group or GPO names across
the entire plan are rejected before changes are made. AD group names may not
exceed 64 characters. An appropriate SAM account name is generated when the
group name cannot be used directly.

`Administrators`, `Remote Desktop Users` and `Users` use well-known SIDs, so
they work on localized Windows installations. Other `LocalGroup` values name
a custom local group that the preference creates if missing.

### Existing objects, repair and logging

When both the named group and GPO already exist, the script skips the computer;
it does not reconcile existing objects or verify that they match the requested
settings. If only a GPO exists, it must be managed by this script, empty and
unlinked before the script will finish it. Existing groups must be global
security groups. Review warnings and partially created objects before retrying.

For a specific computer, use `-RepairServer 'SRV01'` in single-OU mode, or
set `RepairServer` in a job. Repair requires the group and matching managed,
empty, unlinked GPO to exist and only processes that computer.

By default a transcript is appended to `Create-ServerAdminGpo.log` next to the
script. Use `-LogFile 'C:\Logs\gpo.log'` to change it, or `-LogFile ''` to
disable logging. `-WhatIf` does not start a transcript or make changes, but
still reads AD and checks the plan.
