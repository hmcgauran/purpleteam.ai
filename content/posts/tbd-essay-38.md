---
title: "The Identities You Do Not Own: Break-Glass Access and Credentials You Cannot Revoke"
slug: "the-identities-you-do-not-own"
date: 2026-12-24
tags:
  - "Purple Teaming"
  - "Identity"
  - "Detection Engineering"
  - "Programme Operations"
  - post
author: Hugh McGauran
excerpt: "The last essay promised the piece on the identities you do not own. This one covers the provider's break-glass accounts, vendor service principals and federated trusts, and the revocation asymmetry that makes every one of them a grant you can read but cannot end."
layout: layouts/post.njk
permalink: /essays/the-identities-you-do-not-own/
---

The last essay in this thread ended by promising the next one would move from the identities your systems use to the identities you do not own: the engineers, break-glass accounts and service principals a provider holds inside your environment, and what it takes to govern access you cannot revoke. This is that essay.

The runtime was the loading dock. The next stop is the gate where somebody else's people hold the keys. Every identity this thread has covered so far has been yours — minted by your pipeline, stored in your registry, bound to your runtime, visible in your logs. The population this essay covers is the one you do not hold. The account sits in your tenant, but the credential lives in a vault in another company's datacentre, or in a vendor's copy of a certificate, or in the hands of an engineer working from a laptop you have never seen. The grant is legible to you. The ability to end it is not.

## What a provider-held identity actually is

There are four shapes, and each one fails in a different place.

The named engineer account is the easiest to reason about and the most common to get wrong. An MSP creates a real account in your tenant, assigns it a role, and hands the credentials to an engineer whose name changes every eighteen months. You can see the account. You can see that it exists, that it is enabled, that it last authenticated from an address range you do not recognise. What you cannot see is the moment it stops belonging to a human who works there, because the disable happens in the provider's system and reaches you as silence.

The shared administrative account is worse, and it persists because it is convenient. One account, a role assignment of "domain admin equivalent", a password in a shared vault, a phone number that reaches whoever is on call. Everyone with the vault can authenticate as it, and no individual event can be attributed to a person without joining to the vault's access log, which is the provider's log, in the provider's format, exported on the provider's schedule.

The vendor service principal is the shape that surprises people, because it looks like your infrastructure. An OAuth application registration in your tenant, a service principal bound to it, a client secret you stored. If you were lucky the secret is in your vault. If the vendor generated it and kept a copy — which is common, and is how you can rotate a secret you have never seen — then the credential exists in two places and only one of them is yours. Revoking your copy does not revoke theirs, and the vendor's copy keeps authenticating until somebody on their side rotates it and tells you.

The federated trust is the shape with no credential at all. Your identity provider trusts the provider's identity provider to assert a principal. No secret exists to steal, rotate or revoke. The provider's IdP decides who is an engineer; your IdP believes it. If that engineer opens a personal account in the provider's tenant — which engineers do, for convenience, and which is a well-known failure of the vendor side — your estate inherits it, and your revocation options are a support ticket.

There is a common structure underneath all four. The grant is yours to read. The power to end it is somewhere else: a vault you do not hold, a certificate you do not have, an IdP you do not administer, a contract clause you can cite but not execute.

## The emulation moves

Purple teaming a provider population follows the same rule as every emulation in this thread: do not make the machine behave strangely, because a machine behaving strangely is already an alert. Change one thing that is not about behaviour.

**Change the standing grant, keep the workload running.** Ask the provider to move an engineer from a standing administrative role to time-bound elevation tied to a ticket — workload untouched, permissions the same, only the duration and the trigger different. Nothing in your estate changes shape, no session looks unusual, and the grant that could sit open for a year now carries an expiry.

**Exercise the break-glass, do not steal it.** With the provider's cooperation, and ideally with their security lead in the room, trigger the break-glass path for a legitimate reason: a fictional incident, a real support escalation, a test of the escalation chain. Watch what happens on your side. Does a ticket appear, a page, a session, an alert? Does anyone on your side know it has happened while it is happening? The point is not to find out whether the credential works — it works — it is to find out whether your estate can tell the difference between an authorised use and an unauthorised one.

**Change the person, keep the access.** Remove a named engineer on the provider's side, or change the named engineer attached to a shared account, and then watch your own estate for what still answers to the old person: cached sessions, tokens with long lifetimes, a federation claim that names them, a monitoring agent running under a credential issued to them. This is the move that turns an offboarding from a provider's administrative event into something observable on your side.

**Change the trust edge.** Where a vendor authenticates with a secret they hold, require certificate-based access where the private key sits in your hardware module. Where a provider federates into your IdP, require per-engineer, time-bound claims and a named human in the assertion. These are changes to the shape of the relationship, not the workload, so nothing in production behaves differently.

**And then run the null emulation.** Have the provider do something entirely ordinary — raise a payroll query, push a firewall change, open a support session against the system of record — and ask what your own telemetry records. Not what you could reconstruct from the provider if you asked them politely, and not what their contract says is logged. What lands in your SIEM, joined to a ticket, carrying a person, while it is happening. Then ask the provider for their copy of the same three actions and diff it. The gap between the two lists is the number that matters, and it is usually larger than anybody expected.

## The case where the provider's offboarding is not your offboarding

This draws on work with mid-sized enterprises and managed-service providers across regulated and unregulated environments — the details are composite, because the customers are not the lesson and the pattern is.

A further-education college group: 4,600 students, 810 staff, three campuses, and an estates function outsourced to a managed service provider since 2022. Student records, finance and the exam-board submission service sat inside that provider's perimeter, with the provider's engineers holding administrative paths into all of them. A second vendor ran the student-record platform itself and had an application registered in the college's tenant.

The inventory, once somebody joined the provider's PAM exports to the college's identity provider and to the ticketing system, was this. Forty-one provider-held identities in the estate: 19 named engineer accounts in the college's IdP, 8 break-glass accounts whose credentials existed only inside the provider's vault, 6 vendor service principals, 5 federated trusts where the provider's IdP minted the claims, and 3 shared accounts with a payroll bureau.

Two findings did the work. First, the provider had offboarded an engineer eleven weeks earlier: the account was disabled on their side on a Tuesday, and nothing in the college's estate recorded it. A session token the provider's IdP had minted still authenticated for 11 hours afterwards, because the token's lifetime was set by the provider and the college's IdP trusted it without re-authentication. Second, the break-glass accounts had been exercised twice in the previous year, both times during genuine incidents, and both times the record existed only in the provider's vault. The college's monitoring saw nothing, because the provider's PAM logs were not shipped anywhere the college could query.

The null emulation produced the rest. Three legitimate provider actions were run — a payroll query, a firewall change, a support session against the student records system. One was fully traceable from ticket to session to engineer. One was traceable only through the provider's own vault export, which arrives monthly, so the college could have reconstructed it a month later at best. One was traceable only as a session, with no engineer named, because the federated assertion carried a group claim and not a person.

The finding that changed the remediation plan was the shared administrator. Six months earlier, a payroll bureau engineer had used the shared account, out of hours, to solve a data problem the provider had escalated. The session came from an address the college had never seen, the ticket existed in the payroll bureau's system and not the college's, and the audit trail ended at a shared credential. Nothing about it looked like an attack, which is precisely the point: it looked like the only thing that credential is for.

## The three numbers

Three numbers describe whether a provider-held population is governed or merely documented.

The first is the share of provider-held privileges you can end without a third party's cooperation — because you hold the credential, or a copy of it, or a key that would invalidate theirs. It was 12%: five of the forty-one. The three payroll accounts, where the college held the secret, and two of the six vendor service principals, where the vendor had let them take a copy. It became 100%, by moving break-glass credentials into a jointly held vault with dual control, replacing every vendor client secret with certificate-based access keyed in the college's module, and federating with per-engineer claims instead of group claims.

The second is the age of the oldest provider-held credential that had never rotated. Two years seven months, for a service principal the vendor had generated and kept. It became 84 days, with rotation driven from the college's side and the vendor's copy invalidated by the same event.

The third is time-to-detect for provider-originated privileged activity: from the moment it happened to the moment the college's own telemetry shows it, joined to a ticket and a person. Before the work there was no detection at all — the path did not exist, so the answer was not forty days or forty minutes, it was never. It became eleven minutes, and the mechanism was unglamorous: a join between the provider's PAM export, the identity provider's log and the ticketing system, refreshed more often than monthly.

A fourth measurement completes the set, and it is the house measure: paths to Tier Zero, counted from provider-held identities through what they reach, to the resources that cannot be reached from anywhere else. It was 212 before the remediation work and 17 after. The seventeen that remained were each tied to a named engineer, a ticket-backed elevation with an expiry, and a written reason — the first time any of that had been true of anything in this population.

## What a governed provider population looks like

A governed provider population is not one with a good contract. The contract is the most reassuring artefact in the whole arrangement and the least useful, because it is a promise by somebody who cannot act on it at three in the morning, and because a clause about access review and audit rights describes a capability rather than providing it.

What it has is three things written down, and they are the ones the emulation needed.

Every provider-held identity has a named counterpart on your side. Not a team, not a mailbox — a person who knows the provider's engineer by name, knows which ticket they are working, and knows that the access stops when they do. A provider identity with no counterpart on your side is an identity nobody is responsible for, and nobody being responsible for it is the whole problem.

Every provider-held credential is revocable from your side. That means either you hold it, or you hold something that invalidates it — a certificate you can refuse, a trust you can remove, a claim you can decline, a vault entry you can disable. Where the provider holds the only copy, the honest answer is that the access cannot be ended by you, and everything else follows from that admission.

And every provider action lands in telemetry you hold, joined to a ticket and a person, in a period long enough to survive a dispute. When the provider's export arrives monthly, the first three months of an incident are being reconstructed from a conversation rather than a log, and that is the difference between knowing and believing.

## The discipline that makes the provider population countable

The exercise that emulates a credential-driven intrusion with human principals will not tell you whether your provider population is governed, for the reason the last three essays gave: the population holding the privilege was never in scope, and scope is built from the people in the model. Provider identities have to be brought into the model deliberately, which means the joins have to be built deliberately — provider PAM to your identity provider to your ticketing system — and the contract has to sit inside that join rather than be assumed to cover it.

Those joins are unglamorous and they are the same joins as the last four essays, which is the point of a thread. A provider identity becomes governable when somebody decides to pull the provider's log exports into the estate's own telemetry, decides to give the shared account a person instead of a phone number, and decides that the answer to "who can reach the student record system and is not one of us" is worth an afternoon of building.

So the discipline is this. A provider holds an identity in your estate only where you have given it a counterpart, a mechanism to end it, and a record that survives the question. Access you cannot revoke is not a third party's privilege — it is yours, held by somebody else, and it lasts exactly as long as you let the arrangement go unreviewed.

---

This essay continues the identity thread — [Purple Teaming Your Identity Environment](/essays/purple-teaming-your-identity-environment/), [Containing a Credential-Driven Intrusion](/essays/containing-a-credential-driven-intrusion/), [Purple Teaming a PCI Environment](/essays/purple-teaming-a-pci-environment/), [Quarterly Cadence](/essays/quarterly-identity-purple-team-cadence/), [The Joins Nobody Owns](/essays/the-joins-nobody-owns/), [The Principals That Never Log In](/essays/the-principals-that-never-log-in/), [The Principals Nobody Watches](/essays/the-principals-nobody-watches/), [Where the Credentials Are Minted](/essays/where-the-credentials-are-minted/), [Where the Credentials Land](/essays/where-the-credentials-land/), [Where the Artefact Runs](/essays/where-the-artefact-runs/) — and delivers what the last one promised: the identities that live in your estate but belong to somebody else, and the asymmetry between reading a grant and being able to end it. The next essay in this thread moves from the identities a provider holds to the ones a customer holds on you: the entitlements, delegated scopes and app-to-app consents that make your own systems a dependency of somebody else's roadmap, and what it takes to revoke access that other people have cached on your behalf.
