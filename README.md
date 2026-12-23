# Entra Identity Lifecycle Lab

How I build and run identity lifecycle management in Microsoft Entra ID. It covers joiner, mover and leaver flows, privileged access, Conditional Access, and automation with Microsoft Graph PowerShell.

I built everything in a personal test tenant. Names, users and exports are all fake.

## Goals

- Run the full joiner / mover / leaver lifecycle in Entra ID. By hand first, then scripted with Graph PowerShell.
- Least privilege throughout: PIM for admin roles, group-based access, no standing Global Admin for daily work.
- Conditional Access policies that block legacy authentication and require MFA for admins.
- SAML single sign-on through an Entra enterprise application.
- A record of every step: what I configured, why, what broke, and how I checked it.

## The four steps

| Step | Focus | Deliverables |
|------|-------|--------------|
| 1 | Tenant foundation | Break-glass accounts, admin model, test users and groups (Marketing, Sales, IT Admins), Graph PowerShell setup |
| 2 | Access control | Conditional Access (block legacy auth, MFA for admins), PIM eligible Global Admin, group-based app assignment |
| 3 | Lifecycle automation | Joiner / mover / leaver runbooks and scripts, Graph export to CSV, access reviews |
| 4 | Federation and wrap-up | SAML SSO via an enterprise app, write-up of lessons learned |

## Tenant setup so far

- A dedicated test tenant where I'm Global Admin.
- Two emergency access (break-glass) accounts. One uses Authenticator on my phone and the other uses a FIDO2 security key, so one failed method can't lock out both.
- Microsoft Entra ID P2 trial is active.

## Step 1 results

### Users and groups

Six test users and three security groups. Each group works differently on purpose.

| Group | Membership | Why |
|-------|------------|-----|
| SG-Marketing | Dynamic: `user.department -eq "Marketing"` | Access follows the department attribute |
| SG-Sales | Assigned by hand | A contrast to the dynamic group |
| SG-IT-Admins | Role-assignable | Will hold admin roles through PIM in Step 2 |

![SG-Marketing overview showing dynamic membership](docs/01-dynamic-group.png)

### Mover test

I moved one user, Ashley Nas, from Sales to Marketing and back. I only edited the department. Entra handled SG-Marketing, and the audit log shows each change.

| Time (Dec 18) | Change | Made by | Evidence |
|---------------|--------|---------|----------|
| 8:50 PM | Department: Sales to Marketing | Lab admin | [Screenshot](docs/02a-department-change.png) |
| 8:50 PM | Added to SG-Marketing | Microsoft Approval Management | [Screenshot](docs/02b-auto-added.png) |
| 8:54 PM | Department: Marketing to Sales | Lab admin | [Log entry](docs/03a-department-change.png), [old and new values](docs/03b-department-old-new.png) |
| 8:55 PM | Removed from SG-Marketing | Microsoft Approval Management | [Screenshot](docs/04-auto-removed.png) |

Microsoft Approval Management is the name the audit log gives for the automatic group changes. No admin touched the group.

![Audit log entry: Ashley removed from SG-Marketing by Microsoft Approval Management](docs/04-auto-removed.png)

**The gap this exposes:** Ashley stayed in SG-Sales the whole time, even while in Marketing. Nothing removes assigned access when someone changes jobs. That's how access creep starts, and it's why access reviews are part of Step 3.

### Managers set by script

[`Set-Managers.ps1`](scripts/Set-Managers.ps1) sets the manager for three users through Microsoft Graph.

My first run had the pairs reversed, and Graph accepted it without an error. I cleared the wrong links with `Remove-MgUserManagerByRef`, fixed the list and ran it again. A successful run only proves the call worked, so the result needs its own check.

![Jody Stevan's profile with the manager set](docs/05-manager-set.png)

### User report

[`Export-UserReport.ps1`](scripts/Export-UserReport.ps1) exports the test users with their managers and groups to CSV. Here's a [sample report](docs/users-report.sample.csv).

![User report output](docs/06-user-report.png)

Known limits:

- Users with no department are skipped. That keeps admin and break-glass accounts out, but it would also hide a real user with a blank department.
- Manager lookup errors are hidden (`-ErrorAction SilentlyContinue`), so a failed lookup looks the same as no manager. A production version should log those errors.

## Issues I hit and how I fixed them

- **Admin account the tenant couldn't govern.** My first admin was a personal Microsoft account. The tenant saw it as an external user, and its MFA lived outside Entra. I made a cloud-only admin with Authenticator for daily work. The personal account now just owns the subscription for billing.
- **Permanent root-scope access.** The Azure portal flagged elevated access. The personal account held User Access Administrator at root scope (`/`) with no end date. That role can grant any role on every subscription, so I removed it.
- **Global Admin couldn't open Cloud Shell.** Entra directory roles and Azure RBAC are separate systems. Global Admin gives you nothing on Azure resources. I assigned Reader at subscription scope only, the minimum Cloud Shell needs.
- **Graph PowerShell blocked locally.** Windows Application Control blocked a module DLL (`0x800711C7`). I didn't turn the control off. I ran Graph PowerShell from Azure Cloud Shell instead.
- **Device code sign-in blocked (`AADSTS530035`).** Security defaults block device code flow, and I'm keeping them on until Conditional Access replaces them in Step 2. So I signed in with `Get-AzAccessToken -ResourceTypeName MSGraph` and `Connect-MgGraph -AccessToken`, then confirmed it worked with `Get-MgUser`. The catch: this token doesn't support least-privilege `-Scopes`. In production I'd use an app registration with only the permissions it needs.

## Repo layout

```
scripts/   Graph PowerShell scripts (no secrets, no tenant IDs)
docs/      Sanitized screenshots and a sample report
```

## What you won't find here

No tenant IDs, real user principal names, tokens, client secrets or unredacted screenshots. Exports use generated test data only.
