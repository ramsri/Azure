# Azure Resource PIM Activation

Simple PowerShell automation for activating eligible **Azure resource** PIM roles for a user.

This script is intentionally focused on **Azure RBAC PIM for Azure resources** and does **not** handle Microsoft Entra role activation. That decision is deliberate so the script stays simple, portable, and free from Microsoft Graph admin-consent dependencies.

## What It Does

The script:

- Checks that the required `Az` modules are installed
- Prompts for `Connect-AzAccount` only when no active Azure session exists
- Reads all eligible Azure resource PIM assignments for the target user
- Detects roles that are already covered by:
  - active temporary assignments
  - permanent or direct assignments
- Activates any eligible Azure resource roles that are not already covered
- Refreshes active assignments after activation
- Prints a compact summary showing:
  - how many roles were activated
  - how many roles were already active
  - how many eligible assignments are expiring soon
  - the current `Covered until` time for active temporary access

## Why This Script Exists

Many PIM scripts online are built for administrators and try to cover:

- Microsoft Entra roles
- Azure resource roles
- Graph permissions
- interactive role selection
- deactivate/reactivate flows

This script takes a different approach.

It is designed for **individual contributors or support engineers** who want a lightweight command that activates all currently eligible Azure resource roles they need, without maintaining a larger admin-oriented tool.

## Scope

Supported:

- Azure resource PIM role activation
- Eligible role expiry warning summary
- Shared use with standard `Az` PowerShell modules

Not supported:

- Microsoft Entra role activation
- automatic extension of eligible assignments
- role deactivation or reactivation workflows
- interactive role selection menus

## Requirements

- PowerShell 7 or Windows PowerShell
- `Az.Accounts`
- `Az.Resources`
- permission to view and self-activate eligible Azure resource PIM roles

Install required modules if needed:

```powershell
Install-Module Az.Accounts -Scope CurrentUser
Install-Module Az.Resources -Scope CurrentUser
```

## Script

Main script:

- [activate-pim.ps1](./activate-pim.ps1)

## Usage

Basic usage:

```powershell
.\activate-pim.ps1 -UserPrincipalName "user@contoso.com"
```

Custom justification and duration:

```powershell
.\activate-pim.ps1 -UserPrincipalName "user@contoso.com" -Justification "Support work" -DurationHours 4
```

Warn about eligibilities expiring within 14 days:

```powershell
.\activate-pim.ps1 -UserPrincipalName "user@contoso.com" -EligibilityExpiryWarningDays 14
```

## Parameters

### `-UserPrincipalName`

The UPN of the user whose Azure resource PIM assignments should be evaluated and activated.

### `-Justification`

Justification text sent with each self-activation request.

Default:

```text
Work
```

### `-DurationHours`

Activation duration for newly activated Azure resource roles.

Default:

```text
8
```

### `-EligibilityExpiryWarningDays`

How many days ahead the script should check for eligible assignments that are nearing expiry.

Default:

```text
7
```

## Example Output

```text
Existing temporary Azure resource role sessions detected. Continuing to activate any remaining eligible roles.

Activation summary
Azure resource roles activated: 0
Azure resource roles already active: 6
Eligible roles expiring within 7 days: 0
Covered until: 04/24/2026 01:25:05
```

If eligibilities are nearing expiry, the script also prints a short table listing:

- role name
- scope display name
- expiry time

## Design Notes

### Why Microsoft Entra roles are excluded

Microsoft Entra role activation typically relies on Microsoft Graph role management permissions that require admin consent in many tenants. For a shareable self-service script, that adds friction and makes the script harder to use broadly.

This repository keeps the script Azure-resource-only on purpose.

### Why eligible assignments are not auto-extended

Some eligibilities, especially inherited or group-based assignments, cannot be extended directly. Instead of automating a flow that may fail depending on assignment type, the script reports upcoming expiry so the user can review and handle it manually in the Azure portal.

## Troubleshooting

### No active Azure session detected

The script will automatically launch:

```powershell
Connect-AzAccount
```

### Required module is missing

Install the missing module:

```powershell
Install-Module Az.Accounts -Scope CurrentUser
Install-Module Az.Resources -Scope CurrentUser
```

### No roles were activated

Possible reasons:

- all eligible roles are already active
- all eligible roles are already permanently/directly assigned
- there are no eligible Azure resource PIM roles for the user
- the user lacks permission to self-activate a specific role

## Roadmap

Possible future improvements:

- reduce runtime by minimizing duplicate Azure calls
- optionally export results to a file
- optionally format scope names more cleanly
- optionally add a dry-run mode

## License

This project is licensed under the MIT License. See the repository root LICENSE file.


