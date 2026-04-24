<#
.SYNOPSIS
Activates eligible Azure resource PIM roles for a user and summarizes current coverage.

.DESCRIPTION
This script is intended for Azure resource role activation through Azure RBAC PIM.
It does not handle Microsoft Entra role activation.

The script:
- Ensures an Azure session exists.
- Checks that the required Az modules are installed and imports them.
- Resolves the target user by UPN.
- Reads all eligible Azure resource role assignments available to that user.
- Detects currently active temporary assignments and permanent/direct assignments.
- Activates any eligible Azure resource roles that are not already covered.
- Summarizes how many roles were activated, how many were already covered, and how long current temporary access lasts.
- Warns when eligible assignments are approaching expiry and lists them for manual review in the Azure portal.

This script does not attempt to extend eligible assignments automatically because inherited or group-based eligibilities cannot always be extended programmatically.

.PARAMETER UserPrincipalName
The UPN of the user whose Azure resource PIM roles should be evaluated and activated.

.PARAMETER Justification
The justification text sent with each self-activation request. Defaults to "Work".

.PARAMETER DurationHours
The activation duration, in hours, for newly activated Azure resource roles. Defaults to 8.

.PARAMETER EligibilityExpiryWarningDays
The number of days ahead to check for eligible assignments that are nearing expiry. Defaults to 7.

.OUTPUTS
Console output only.

.EXAMPLE
.\activate-pim.ps1 -UserPrincipalName "user@contoso.com"

Activates all eligible Azure resource roles for the specified user that are not already active or permanently assigned.

.EXAMPLE
.\activate-pim.ps1 -UserPrincipalName "user@contoso.com" -Justification "Support" -DurationHours 4

Activates eligible Azure resource roles for 4 hours using the supplied justification.

.EXAMPLE
.\activate-pim.ps1 -UserPrincipalName "user@contoso.com" -EligibilityExpiryWarningDays 14

Reports eligible Azure resource roles that will expire within the next 14 days.

.NOTES
Requirements:
- Az.Accounts and Az.Resources modules
- Permission to view and self-activate eligible Azure resource roles

Behavior notes:
- Permanent/direct assignments are counted as already covered and are not re-activated.
- Temporary active sessions are refreshed after activation so "Covered until" reflects the latest current state.
- Expiring eligibilities are reported for manual follow-up rather than auto-extension.
#>
[CmdletBinding()]
param (
    [Parameter(Mandatory = $true)]
    [string]$UserPrincipalName,

    [Parameter()]
    [string]$Justification = "Work",

    [Parameter()]
    [ValidateRange(1, 24)]
    [int]$DurationHours = 8,

    [Parameter()]
    [ValidateRange(1, 30)]
    [int]$EligibilityExpiryWarningDays = 7
)

function Ensure-AzSession {
    $context = Get-AzContext -ErrorAction SilentlyContinue
    if (-not $context -or -not $context.Account) {
        Write-Host "No active Azure session detected. Launching Connect-AzAccount..." -ForegroundColor Yellow
        Connect-AzAccount | Out-Null
    }
}

function Ensure-RequiredModules {
    $requiredModules = @(
        "Az.Accounts",
        "Az.Resources"
    )

    foreach ($moduleName in $requiredModules) {
        $availableModule = Get-Module -ListAvailable -Name $moduleName | Sort-Object Version -Descending | Select-Object -First 1
        if (-not $availableModule) {
            throw "Required module '$moduleName' is not installed. Install it with: Install-Module $moduleName -Scope CurrentUser"
        }

        Import-Module $availableModule.Name -ErrorAction Stop | Out-Null
    }
}

function Get-DirectoryUserId {
    param (
        [string]$Upn
    )

    return (Get-AzADUser -UserPrincipalName $Upn).Id
}

function Get-AzureResourceActiveSessions {
    $activeSessions = @()
    $subscriptions = Get-AzSubscription -WarningAction SilentlyContinue

    foreach ($subscription in $subscriptions) {
        try {
            Set-AzContext -SubscriptionId $subscription.Id -ErrorAction Stop -WarningAction SilentlyContinue | Out-Null
        }
        catch {
            continue
        }

        $scope = "/subscriptions/$($subscription.Id)/"
        $activeRoles = Get-AzRoleAssignmentScheduleInstance -Scope $scope -Filter "asTarget()" -ErrorAction SilentlyContinue

        foreach ($activeRole in @($activeRoles)) {
            $endDateTimeLocal = $null
            if ($activeRole.EndDateTime) {
                $endDateTimeLocal = ([DateTimeOffset]$activeRole.EndDateTime).ToLocalTime().DateTime
            }

            $activeSessions += [PSCustomObject]@{
                Provider                = "AzureResources"
                SubscriptionName        = $subscription.Name
                RoleName                = $activeRole.RoleDefinitionDisplayName
                RoleDefinitionId        = $activeRole.RoleDefinitionId
                Scope                   = $activeRole.Scope
                ScopeDisplayName        = $activeRole.ScopeDisplayName
                EndDateTime             = $endDateTimeLocal
                Status                  = $activeRole.Status
            }
        }
    }

    return $activeSessions
}

function Get-AzureResourceEligibleRoles {
    $eligibleRoles = Get-AzRoleEligibilitySchedule -Scope "/" -Filter "asTarget()" -ErrorAction SilentlyContinue

    return $eligibleRoles |
        Group-Object RoleDefinitionId, Scope |
        ForEach-Object { $_.Group[0] }
}

function Get-EligibleRolesExpiringSoon {
    param (
        [object[]]$EligibleRoles,
        [int]$WarningDays
    )

    $cutoff = (Get-Date).AddDays($WarningDays)

    return @(
        $EligibleRoles | Where-Object {
            $_.EndDateTime -and
            ([DateTimeOffset]$_.EndDateTime).ToLocalTime().DateTime -le $cutoff
        } | ForEach-Object {
            [PSCustomObject]@{
                RoleName         = $_.RoleDefinitionDisplayName
                ScopeDisplayName = $_.ScopeDisplayName
                EndDateTime      = ([DateTimeOffset]$_.EndDateTime).ToLocalTime().DateTime
            }
        }
    )
}

function Activate-AzureResourceRoles {
    param (
        [string]$UserId,
        [object[]]$ActiveSessions
    )

    $activatedCount = 0
    $temporaryActiveCount = 0
    $permanentAssignmentCount = 0
    $eligibleRoles = Get-AzureResourceEligibleRoles

    foreach ($eligibleRole in @($eligibleRoles)) {
        $existingSession = $ActiveSessions | Where-Object {
            $_.Provider -eq "AzureResources" -and
            $_.RoleDefinitionId -eq $eligibleRole.RoleDefinitionId -and
            $_.Scope -eq $eligibleRole.Scope
        }

        if ($existingSession) {
            if ($existingSession.EndDateTime) {
                $temporaryActiveCount++
            }
            else {
                $permanentAssignmentCount++
            }
            continue
        }

        $roleDefinitionId = if ($eligibleRole.RoleDefinitionId -match '[0-9a-fA-F\-]{36}$') {
            $matches[0]
        }
        else {
            $eligibleRole.RoleDefinitionId
        }

        $params = @{
            Name                      = (New-Guid).Guid
            Scope                     = $eligibleRole.Scope
            PrincipalId               = $UserId
            RoleDefinitionId          = $roleDefinitionId
            ScheduleInfoStartDateTime = Get-Date -Format o
        }

        try {
            $request = New-AzRoleAssignmentScheduleRequest @params `
                -ExpirationDuration ("PT{0}H" -f $DurationHours) `
                -ExpirationType AfterDuration `
                -RequestType SelfActivate `
                -Justification $Justification `
                -ErrorAction Stop

            Write-Host "Azure resource activation submitted: $($eligibleRole.RoleDefinitionDisplayName) [$($eligibleRole.ScopeDisplayName)]" -ForegroundColor Green

            do {
                Start-Sleep -Seconds 5
                $status = Get-AzRoleAssignmentScheduleRequest -Scope $eligibleRole.Scope -Name $request.Name -Filter "asTarget()" -ErrorAction SilentlyContinue
            } while ($status -and ($status.Status -eq "PendingApproval" -or $status.Status -eq "PendingProvisioning"))

            if ($status) {
                Write-Host "Azure resource activation status: $($status.RoleDefinitionName) -> $($status.Status)" -ForegroundColor Yellow
            }

            $activatedCount++
        }
        catch {
            Write-Host "Azure resource activation skipped: $($eligibleRole.RoleDefinitionDisplayName) [$($eligibleRole.ScopeDisplayName)] - $($_.Exception.Message)" -ForegroundColor Red
        }
    }

    return [PSCustomObject]@{
        ActivatedCount           = $activatedCount
        TemporaryActiveCount     = $temporaryActiveCount
        PermanentAssignmentCount = $permanentAssignmentCount
    }
}

try {
    Ensure-RequiredModules
    Ensure-AzSession

    $userId = Get-DirectoryUserId -Upn $UserPrincipalName
    if (-not $userId) {
        Write-Error "Failed to find user with UPN: $UserPrincipalName"
        return
    }

    $eligibleRoles = @(Get-AzureResourceEligibleRoles)
    $expiringEligibleRoles = @(Get-EligibleRolesExpiringSoon -EligibleRoles $eligibleRoles -WarningDays $EligibilityExpiryWarningDays)
    $activeSessions = @(Get-AzureResourceActiveSessions)
    if ((@($activeSessions | Where-Object { $_.EndDateTime })).Count -gt 0) {
        Write-Host "Existing temporary Azure resource role sessions detected. Continuing to activate any remaining eligible roles." -ForegroundColor Yellow
    }

    $azureResult = Activate-AzureResourceRoles -UserId $userId -ActiveSessions $activeSessions
    $refreshedActiveSessions = @(Get-AzureResourceActiveSessions)
    $refreshedTemporarySessions = @($refreshedActiveSessions | Where-Object { $_.EndDateTime })
    $alreadyActiveTotal = $azureResult.TemporaryActiveCount + $azureResult.PermanentAssignmentCount

    Write-Host ""
    Write-Host "Activation summary" -ForegroundColor Cyan
    Write-Host "Azure resource roles activated: $($azureResult.ActivatedCount)"
    Write-Host "Azure resource roles already active: $alreadyActiveTotal"
    Write-Host "Eligible roles expiring within $EligibilityExpiryWarningDays days: $($expiringEligibleRoles.Count)"

    if ($expiringEligibleRoles.Count -gt 0) {
        $nextEligibilityExpiry = ($expiringEligibleRoles | Sort-Object EndDateTime | Select-Object -First 1).EndDateTime
        Write-Host "Next eligible role expiry: $nextEligibilityExpiry"
        Write-Host ""
        Write-Host "Eligible roles nearing expiry" -ForegroundColor Yellow
        $expiringEligibleRoles |
            Sort-Object EndDateTime, RoleName, ScopeDisplayName |
            Format-Table RoleName, ScopeDisplayName, EndDateTime -AutoSize
    }

    if ($refreshedTemporarySessions.Count -gt 0) {
        $coveredUntil = ($refreshedTemporarySessions | Sort-Object EndDateTime | Select-Object -Last 1).EndDateTime
        Write-Host "Covered until: $coveredUntil"
    }
    else {
        Write-Host "Renew After: $((Get-Date).AddHours($DurationHours))"
    }
}
catch {
    Write-Error "An error occurred: $_"
}
