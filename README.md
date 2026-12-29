# Entra Identity Lifecycle Lab

This is my hands-on lab for running the identity lifecycle in Microsoft Entra ID: joiners, movers and leavers, admin access, Conditional Access, and scripts in Microsoft Graph PowerShell.

It all lives in a personal test tenant. The names, users and exports are fake.

## Goals

- Run the full joiner / mover / leaver lifecycle in Entra ID, by hand first and then with Graph PowerShell scripts.
- Keep access to the minimum. Admin roles go through PIM, app access goes through groups, and my daily account has no standing Global Admin.
- Use Conditional Access to block legacy authentication and device code sign-in, and to require MFA for everyone.
- Set up SAML single sign-on through an Entra enterprise application.
- Write down what I configured and why, what broke, and how I checked it.

## The four steps

| Step | Focus | Deliverables |
|------|-------|--------------|
| 1 | Tenant foundation | Break-glass accounts, admin model, test users and groups (Marketing, Sales, IT Admins), Graph PowerShell setup |
| 2 | Access control | Conditional Access (block legacy auth and device code sign-in, MFA for admins, MFA for all users), PIM eligible Global Admin, group-based app assignment |
| 3 | Lifecycle automation | Joiner / mover / leaver runbooks and scripts, Graph export to CSV, access reviews |
| 4 | Federation and wrap-up | SAML SSO via an enterprise app, write-up of lessons learned |

## Tenant setup so far

- The tenant is only used for this lab. My daily admin account is eligible for Global Admin, and I activate the role only when I need it.
- There are two emergency access (break-glass) accounts. One uses Authenticator on my phone and the other uses a FIDO2 security key, so one failed method can't lock out both.
- I'm on a Microsoft Entra ID P2 trial.

## Step 1 results

### Users and groups

I made six test users and three security groups. Each group works differently on purpose.

| Group | Membership | Why |
|-------|------------|-----|
| SG-Marketing | Dynamic: `user.department -eq "Marketing"` | Access follows the department attribute |
| SG-Sales | Assigned by hand | A contrast to the dynamic group |
| SG-IT-Admins | Role-assignable | Can hold admin roles. In Step 2 I made Lab Admin eligible directly, not through this group |

![SG-Marketing overview showing dynamic membership](docs/01-dynamic-group.png)

*This is the rule I started with, and the one used in the mover test below. In Step 3 I changed it to [require an enabled account too](#getting-leavers-out-of-the-dynamic-group).*

### Mover test

I moved one test user, Ashley Nas, from Sales to Marketing and back. The only thing I edited was the department. Entra updated SG-Marketing by itself, and the audit log shows each change.

| Time (Dec 18) | Change | Made by | Evidence |
|---------------|--------|---------|----------|
| 8:50 PM | Department: Sales to Marketing | Lab admin | [Screenshot](docs/02a-department-change.png) |
| 8:50 PM | Added to SG-Marketing | Microsoft Approval Management | [Screenshot](docs/02b-auto-added.png) |
| 8:54 PM | Department: Marketing to Sales | Lab admin | [Log entry](docs/03a-department-change.png), [old and new values](docs/03b-department-old-new.png) |
| 8:55 PM | Removed from SG-Marketing | Microsoft Approval Management | [Screenshot](docs/04-auto-removed.png) |

Microsoft Approval Management is how the audit log labels the automatic group changes. No admin touched the group.

![Audit log entry: Ashley removed from SG-Marketing by Microsoft Approval Management](docs/04-auto-removed.png)

But Ashley stayed in SG-Sales the whole time, even while in Marketing. I'd assigned that group by hand, and nothing takes assigned access away when someone changes jobs. That's how access creep starts, so access reviews are part of Step 3.

### Managers set by script

[`Set-Managers.ps1`](scripts/Set-Managers.ps1) sets the manager for three users through Microsoft Graph.

I got the pairs backwards on the first run, and Graph accepted it without an error. I cleared the wrong links with `Remove-MgUserManagerByRef`, fixed the list and ran it again. The script finishing without errors told me nothing about whether the managers were right, so I had to check that separately.

![Jody Stevan's profile with the manager set](docs/05-manager-set.png)

### User report

[`Export-UserReport.ps1`](scripts/Export-UserReport.ps1) exports the test users to CSV, with their managers and groups. Here's a [sample report](docs/users-report.sample.csv).

![User report output](docs/06-user-report.png)

Known limits:

- It skips users with no department. That keeps admin and break-glass accounts out, but a real user with a blank department would go missing too.
- Manager lookup errors are hidden (`-ErrorAction SilentlyContinue`), so a failed lookup looks the same as having no manager. In production I'd log those errors.

## Step 2 results

### Conditional Access

I replaced security defaults with three policies, then added a fourth, CA04, the next day. All four are on.

| Policy | What it does | How I checked it |
|--------|--------------|------------------|
| CA01-Block-Legacy-Auth | Blocks legacy authentication | What If tool only |
| CA02-MFA-Admins | Requires MFA for admin roles | Real Lab Admin sign-in: [Success](docs/08-ca-signin-result.png) |
| CA03-MFA-All-Users | Requires MFA for everyone else too | Same sign-in: [Success](docs/08-ca-signin-result.png) |
| CA04-Block-Device-Code | Blocks device code sign-in | Real device code sign-in: [Blocked](docs/16-ca04-device-code-blocked.png) |

CA03 is there because turning off security defaults would have left normal users with no MFA requirement.

![Conditional Access policy list with all four policies on](docs/07-ca-policies-on.png)

I excluded both break-glass accounts from all four policies, so a bad policy can't lock me out. I tested a sign-in with each one as well.

Before CA04 existed, I ran some What If tests. The screenshots don't show which user I selected, so here's what I picked:

| User | Client app | Result |
|------|------------|--------|
| Ashley Nas | Other clients (legacy) | [CA01 would block it](docs/09-whatif-legacy-block.png). CA03 also applies. |
| Emergency Access 01 | Other clients (legacy) | [No policy applies](docs/10-whatif-breakglass-excluded.png) |

I ran What If for Emergency Access 02 too, and no policy applied there either.

What If only simulates a sign-in. I haven't tested CA01 against a real legacy one.

### Blocking device code sign-in

Security defaults had been blocking device code sign-in. My first three policies didn't, so I'd reopened it when I turned security defaults off. That's a phishing risk: an attacker can send someone a real Microsoft code and get signed in as them. I added CA04 to block it.

My first version didn't work. I'd saved it as On without setting any users, so it applied to nobody. I found out from the sign-in log for the 2:12 PM test below, where the policy was enabled but [Lab Admin was "Not matched"](docs/17-ca04-user-not-matched.png).

| Time (Dec 24) | Test | Result |
|---------------|------|--------|
| 2:12 PM | Device code sign-in, no users set | Signed in. The log showed CA04 as Not applied. |
| About 8:15 PM | Same test, all users included except the break-glass accounts | [Blocked, error 53003](docs/16-ca04-device-code-blocked.png) |

After that, a normal Lab Admin sign-in in a clean private window still worked.

![Device code sign-in to Microsoft Azure CLI blocked with error 53003](docs/16-ca04-device-code-blocked.png)

*The timestamp in the screenshot is in UTC.*

CA04 was set to On during that first test and still did nothing. I only caught it because I tried a real sign-in.

Something else happened, though I only saw it once. A private window was blocked at the Azure portal, and the log listed device code flow as the original transfer method. I think it reused the session from my 2:12 PM test. That fits how Microsoft describes [protocol tracking](https://learn.microsoft.com/entra/identity/conditional-access/concept-authentication-flows), where a session started with a device code stays subject to the policy.

### Just-in-time Global Admin

My daily admin account, Lab Admin, used to be a permanent Global Admin. Now it's only eligible. When I need the role, I activate it in Privileged Identity Management (PIM) with MFA and a written reason, and it lasts [two hours at most](docs/11-pim-role-settings.png).

My first activation was for one hour. The log shows who asked, why, and when it would end. It expired by itself, and Lab Admin went back to being eligible only.

![PIM audit entry for the Global Administrator activation, with the reason and expiry time](docs/12-pim-activation-log.png)

I also removed Global Admin from my personal account. It still owns the Azure subscription, and CA03 made it register MFA in this tenant.

Only the two break-glass accounts now hold standing admin roles in Entra. The screenshot only shows Global Administrator, but I checked the other roles in PIM too.

![Active Global Administrator assignments: only the two emergency access accounts](docs/13-standing-global-admins.png)

### App access that follows the department

I added the Microsoft Entra SAML Toolkit as an enterprise app, set it to require assignment, and [assigned SG-Marketing](docs/14-app-group-assigned.png). No user is assigned directly.

Then I moved Ashley from Sales to Marketing and back again, editing only the department.

| Ashley's department | App assignment |
|---------------------|----------------|
| Sales | [None](docs/15a-app-before.png) |
| Marketing | [SAML Toolkit, through SG-Marketing](docs/15b-app-added.png) |
| Sales again | [None](docs/15c-app-removed.png) |

![Ashley's Applications page showing the SAML Toolkit assigned through SG-Marketing](docs/15b-app-added.png)

So the assignment follows the department. I haven't tried signing in to the app yet, because single sign-on comes in Step 4.

### Known limits

Conditional Access:

- Nothing alerts me when a break-glass account signs in. I'd want that alert in production.
- The break-glass accounts skip the legacy auth block too. Microsoft still [enforces MFA on its admin portals](https://learn.microsoft.com/en-us/entra/identity/authentication/concept-mandatory-multifactor-authentication) for them, but that doesn't cover every sign-in.
- CA02 accepts any MFA method, so an admin could still be phished. A phishing-resistant requirement would be stronger.
- I haven't re-tested the break-glass accounts since adding CA04. The policy excludes them, but I haven't proven that it works.

PIM:

- Nobody approves an activation, because I'm the only admin.
- PIM can accept MFA from the current session, so I won't always get a fresh prompt when I activate.
- I used Global Admin for the app work, when Cloud Application Administrator would have been enough.

App access:

- The app has no automatic provisioning. If someone leaves, an account created inside the app would still be there.
- If the department field is wrong, the access is wrong too.

## Step 3 results

So far this step covers leavers. The joiner script and access reviews are still to do.

### Offboarding a leaver

[`Disable-Leaver.ps1`](scripts/Disable-Leaver.ps1) takes one username and offboards that account. I ran each action by hand first, on a user called Test Leaver, then put them together in a script.

| Order | What the script does | Why it's there |
|-------|----------------------|----------------|
| 1 | Checks that my admin role is active | If it isn't, the script stops before changing anything |
| 2 | Shows the user's name and groups, and waits for `YES` | A typo in the username could offboard the wrong person |
| 3 | Disables the account | Blocks new sign-ins |
| 4 | Revokes sessions | Existing sessions can't be renewed |
| 5 | Resets the password to a random one it never displays | If someone re-enables the account by mistake, the old password won't work |
| 6 | Removes assigned groups and lists the dynamic ones as skipped | Members of a dynamic group can't be removed by hand |
| 7 | Reads the account back from Entra and prints its state | Shows what actually changed |

Cutting access comes before the group cleanup on purpose. If the script fails partway through the groups, the person is already locked out.

After I disabled the account by hand, I tried to sign in as Test Leaver. It was refused, and the sign-in log gave [error 50057, account disabled](docs/19-leaver-signin-blocked.png).

### Why the script checks my role first

During the manual test, removing SG-Sales failed with a 403. The account was already disabled by then and the password was reset, but the group was still there. My PIM activation had probably run out, though I didn't confirm that. I reconnected and the removal worked.

That's why the role check is the first thing the script does. I tested it with the role off and it stopped, then activated the role and it passed.

### Running it with less access

| Run (Dec 28) | Role | Result |
|--------------|------|--------|
| First, answered with Enter | Global Administrator | Cancelled, nothing changed |
| 12:26 PM | Global Administrator | All steps finished |
| 1:14 PM | User Administrator, with Global Administrator off | All steps finished |

Global Administrator was far more than this job needs. I made Lab Admin eligible for User Administrator in PIM, changed the check in the script, re-enabled Test Leaver, put them back in SG-Sales and ran it again. The version in this repo asks for User Administrator.

![Output of the 1:14 PM run: account disabled, SG-Sales removed, SG-Marketing skipped as dynamic](docs/18-leaver-script-run.png)

SG-Marketing is still listed under "Groups left" in that output. The script can't remove it, so Entra has to.

### Getting leavers out of the dynamic group

At first Entra wouldn't have removed it. The SG-Marketing rule only looked at the department, so a disabled user in Marketing stayed a member. I changed [the rule](docs/20-dynamic-rule-enabled.png) to require an enabled account as well:

```
(user.department -eq "Marketing") and (user.accountEnabled -eq true)
```

| What I changed | What Entra did | Time it took |
|----------------|----------------|--------------|
| Saved the new rule, with Test Leaver already disabled | Removed them from SG-Marketing | 1 hour 49 minutes |
| Re-enabled the account | Added them back | About 2 minutes |
| Disabled it with the script (12:26 PM run) | [Removed them again](docs/21-leaver-auto-removed.png) | About 1 minute |

I timed each of these once, so they aren't typical speeds. A leaver can stay in a dynamic group for a while after the script finishes, and someone should check that they've gone.

### Known limits

- I've only tested it on one ordinary user.
- User Administrator can't reset passwords for highly privileged admins, or for members of a role-assignable group like SG-IT-Admins. Offboarding an admin needs a stronger role and its own process.
- It doesn't look for admin roles, groups the person owns, or access assigned to them directly.
- Access tokens that were already issued [can keep working until they expire](https://learn.microsoft.com/en-us/entra/identity/users/users-revoke-access), usually after about an hour. Some apps also keep their own sessions, which Entra can't end.
- The person's registered devices aren't disabled. Microsoft includes that in its own steps.
- The role check only runs at the start. If the role expires mid-run, the script can still stop halfway.
- It doesn't save a log. The only records are what's on screen and the Entra audit log.

## Issues I hit and how I fixed them

- **The tenant couldn't govern my first admin account.** It was a personal Microsoft account, so the tenant saw it as an external user and its MFA lived outside Entra. I made a cloud-only admin with Authenticator for daily work. The personal account lost Global Admin in Step 2 and now just owns the Azure subscription.
- **My personal account had permanent root-scope access.** The Azure portal flagged it. The account held User Access Administrator at root scope (`/`) with no end date. That role can grant any role on every subscription, so I removed it.
- **Global Admin couldn't open Cloud Shell.** Entra directory roles and Azure RBAC are separate systems, so Global Admin gives you nothing on Azure resources. I assigned Reader at subscription scope only, which is the minimum Cloud Shell needs.
- **Windows blocked Graph PowerShell on my PC.** Windows Application Control stopped a module DLL from loading (`0x800711C7`). I left the control on and ran Graph PowerShell from Azure Cloud Shell instead.
- **Device code sign-in failed (`AADSTS530035`).** Security defaults block device code flow. I left them on until Conditional Access replaced them in Step 2, where CA04 now does the blocking. To get in, I used `Get-AzAccessToken -ResourceTypeName MSGraph` and `Connect-MgGraph -AccessToken`, then confirmed it worked with `Get-MgUser`. The downside is that this token doesn't support least-privilege `-Scopes`. In production I'd use an app registration with only the permissions it needs.
- **The admin buttons went grey while I was setting up the app.** My Global Admin activation had run out. I activated it again and carried on.

## Repo layout

```
scripts/   Graph PowerShell scripts (no secrets, no tenant IDs)
docs/      Sanitized screenshots and a sample report
```

## What you won't find here

There are no tenant IDs, real user principal names, tokens, client secrets or unredacted screenshots in this repo. The exports only contain generated test data.
