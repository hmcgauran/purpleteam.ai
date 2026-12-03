---
title: "Where the Credentials Are Minted: Purple Teaming the CI/CD Pipeline"
slug: "where-the-credentials-are-minted"
date: 2026-12-03
tags:
  - "Purple Teaming"
  - "Identity"
  - "Detection Engineering"
  - "Programme Operations"
  - post
author: Hugh McGauran
excerpt: "The last essay promised the piece on where credentials are minted. This is it: the pipeline as an identity issuer, the five moves that expose what it grants, and the null emulation that shows the difference between a credential you can revoke and one that was never issued to anybody."
layout: layouts/post.njk
permalink: /essays/where-the-credentials-are-minted/
---

The last essay in this thread ended by promising the next one would move from the credentials that are counted to the place where they are minted: the CI/CD pipeline, which no essay in this corpus has covered, and which is where build systems issue, rotate and grant credentials on their own schedule. This is that essay.

Every credential population in this thread has been treated as something you find and then govern: count them, join them to their owners, build a baseline, detect against it. That framing is right for credentials that already exist and wrong for the ones that do not. A pipeline does not store credentials so much as manufacture them, on a schedule nobody set, for consumers nobody named.

## What a pipeline actually is

A pipeline is an identity issuer wearing a build tool's clothes. Three capabilities sit inside it, and they are constantly confused.

The first is holding. A pipeline holds secrets — cloud keys, registry tokens, signing keys, database credentials — long-lived, copied out of a secret store into the job environment, on behalf of nobody in particular rather than the team that owns what they unlock. The second is minting: creating a credential that did not exist before. A federated token that expires in an hour, a service account in the identity provider, a deployment role in the cloud, an API key written into a secret store. The third is granting, and that is where the two meet. When the pipeline mints a credential it also decides what that credential can reach — on behalf of a system, at a moment in the night, with no human in the loop who has read the template that produced the grant.

Holding is a storage problem, and it is where most organisations have made real progress. Minting is where the edge is, because a mint is invisible to the identity team by default. The identity provider's view of a federated pipeline is a trust relationship with a repository, not an account. Nothing appears in the human-principal report. Nothing appears in the machine-principal inventory the last two essays were about. The credential exists for the length of a job, it is used, it is gone, and the only artefact of its life is a line in a CI audit log nobody queries, attached to a pipeline definition no identity review has ever read.

That is a different gap from the ones closed so far. The earlier gaps were about credentials you could see but could not explain. The pipeline gap is about credentials that never appear at all, and you cannot join your way to a credential issued to a subject the system of record does not treat as an account.

## The emulation moves

A purple team emulating a credential-driven intrusion with human principals will not find any of this. Scope is built from the people in the model, and the pipeline's principals are not people, so the pipeline has to be exercised deliberately. A pipeline is metronomic. It authenticates from the same runner, at the same hour, against the same target, every time. There is no pattern to break, exactly as with the machine principals in the last essay. So the emulation inverts again: make the pipeline behave exactly as designed, and change one thing that is not about its behaviour.

Five moves do this work.

**Change the definition, not the run.** The pipeline does what it always does — same trigger, same branch, same artefact — but the definition it executes is one you wrote. If the pipeline holds a cloud role that can create identities, and the template granting that role lives in a file a contributor can edit, then the pipeline is a credential factory you can point wherever you like. The build succeeds, the signature validates, and nothing about the run looks wrong. The definition is what is wrong, and the detection is a review of what changed in it, not a monitor of what the pipeline did.

**Change the trigger.** Who can cause the mint? A tag pushed by someone outside the team, a pull request from a fork, a webhook from an integration, a scheduled job firing off a configuration file an outsider can reach. The trigger is the trust boundary, and it is usually undocumented. Nobody can tell you which of your pipelines can be started by something outside the repository.

**Change the consumer.** The pipeline mints a credential for a downstream system — a deployment target, a service, a package registry — and it mints it for whatever the template names. Change the name and the credential is issued to the wrong subject with the wrong scope, and the run is entirely normal.

**Change the secret out loud.** Does the pipeline leak its own material? Any step that echoes an environment, prints a resolved variable, writes a debug bundle or uploads a diagnostic artefact turns a secret into a log line — readable, indexable, forwardable to a SIEM, retained under a different policy than the secret store. A pipeline that prints its own environment has turned a grant into a disclosure that outlives it.

**And then run the null emulation.** Trigger the legitimate pipeline, unchanged, and ask what fires. Not what could fire — what actually produces an alert, a case or a dashboard entry. If the answer is nothing, then a mint that goes wrong is not a detection event, because the mint that went right was never visible either. An attacker who gets the pipeline to issue the wrong credential does not have to be subtle. They need the absence of telemetry the defender already has.

## The case where the mint was invisible

This draws on work with mid-sized enterprises and managed-service providers across regulated and unregulated environments — the specifics are composite, because the customers are not the lesson and the pattern is.

A hospital group: seven sites, a shared services centre, about 5,400 staff, and an in-house platform team of twenty-six who had, over four years, quietly become the author of most of the group's internal software. The team worked in a hosted CI system with a self-hosted runner fleet for software that had to run inside the hospital network, and a legacy job server for a set of integrations nobody wanted to touch. They had run the identity exercises from the last two essays — join inventory, counted service accounts, baselines for the machine principals that mattered. The pipeline was in none of it.

The inventory of pipeline-held capability, once somebody looked, was this. 260 pipeline definitions across the three systems, holding 1,140 long-lived secrets with a median age of two years and one month and an oldest of six years and two months — all predating the federation feature the hosted CI system had offered for three of those years. Federation was available and unused. The practical pattern was a developer pasting a cloud access key into the secret store for the pipeline to read on every run.

The number that changed the conversation was not the secret count. It was this: 41 of the 260 pipelines had, by their own configuration, the technical ability to create a credential that was not derived from anything they held. Twenty-two could mint a federated token into the cloud account. Nine could call the identity provider's application-registration API and create a service account. Ten carried a template that deployed a static key into a secret store and wrote it into another system's configuration — a credential mint written as a text file, the slowest way to do it and the one most likely to be templated from a shared library.

The null emulation produced the rest. Thirty-eight legitimate pipelines were triggered unchanged. Thirty-four produced nothing in the identity provider: the credential existed for the duration of a job and left no account-shaped trace, because the subject was a trust relationship with a repository and not a principal. Three produced a line in the cloud audit log. One produced a line in the secret manager, in an audit trail that existed for compliance and was connected to nothing that alerts. Not one produced an alert, a case or a dashboard entry.

Then the exercises. The definition-change move produced the finding that changed the remediation plan: a hosted pipeline whose template lived in a file any contributor could edit, holding a role that could create credentials in the cloud account. The run was clean, the artefact was signed, and the credential that came out the other end was not one anybody had provisioned. It was caught by joining pipeline definitions to the cloud roles their templates could reach — a join that took three weeks, because the mapping from template to granted role lived only in the pipeline team's heads.

The trigger move produced a smaller finding and a worse habit: 61 pipelines could be triggered by a source outside their own repository, and on the legacy job server nobody could produce a list of who those sources were. The secret-out-loud move produced the one the platform team found hardest to unlearn: eleven pipelines echoed environment variables into build output, in logs retained for ninety days in a SIEM, in a group where the secrets involved included a certificate private key that had signed the software running on the hospital's own network.

## The three numbers

Three numbers describe whether a pipeline population is governed or merely running.

The first is the share of pipeline-issued credentials that are short-lived — minted per run, expiring without anybody remembering to expire them. Not the share of pipelines configured for federation, which is a number about intent, but the share of issuances that produced a credential whose lifetime was shorter than the job that used it. At the hospital group it was 23%, because the federated pipelines were the recent ones and the static-key pipelines held the old integrations. After the work it was 86%, and the 14% that remained fed a third-party system that accepted nothing but a static key.

The second is the age of the oldest pipeline-held secret that predates the platform's own federation feature, because the gap between what the platform offers and what the pipeline uses measures how long a grant has been sitting unexamined. At the hospital group it was six years and two months. It became five months, and the five months was a customer integration with a contractual key-rotation clause nobody had wanted to trigger.

The third is time-to-detect for a pipeline-issued credential, measured the way the last essay measured it: from the first use of a credential the pipeline should not have issued, to the point where an analyst holds identity, source, target and time joined. It was eleven days. The comparable figure for a human credential reused from a personal laptop was forty-three minutes. Eleven days is not a slow detection. It is no detection, followed by an accidental one.

A fourth measurement completes the set, and it is the house measure: paths to Tier Zero, counted from the pipeline identities that could mint a credential reaching a Tier Zero resource, measured against the actual joins. It was 640 before the remediation work and 74 after. The 74 that remained were the pipelines that legitimately had to reach Tier Zero, and each had a named owner and a written reason — the first time either had been true of anything here.

## What a visible mint looks like

A governed pipeline is not one with better secrets. It is one with three things written down, and they are the ones the emulation needed.

It has a trigger list: every source that can cause a pipeline to run, and who is allowed to be that source. It has a definition history: who changed the template, what the change added, and which grants it could reach. And it has a grant record: the credentials the pipeline issued, held against the templates and jobs that issued them, so a credential with an unexpected consumer traces back to the pipeline and the change that produced it.

The telemetry has to follow. A federated mint is only an improvement on a static key if something downstream can tell the pipeline's own use of the trust from somebody else's. That is what the audience claim, the session name and the pipeline reference in the token are for. Without them a short-lived credential is not a shorter grant. It is a longer one with an expiry date, because the pipeline and the attacker are using it and the identity provider cannot tell which is which.

The numbers moved like this. Short-lived issuance went from 23% to 86%. The oldest pre-federation secret went from six years and two months to five months. Time-to-detect went from eleven days to twenty-two minutes.

## The discipline that makes the pipeline countable

The exercise that emulates a credential-driven intrusion with human principals will never tell you whether your pipelines are governed, for the reason the last essay gave: the population holding the privilege was never in scope. The pipeline has to be brought into the model deliberately, which means it has to be joined deliberately — to the identity provider, to the secret store, to the cloud role it can reach, to the artefact registry it pushes to. Those joins cross four systems owned by four teams, and the CI team is usually not in the room when the identity review happens.

The pipeline is also where a grant becomes a supply chain. One pipeline's minted credential is another pipeline's input, and what it reaches is not what the pipeline reaches directly. Counting that is neither a pipeline exercise nor an identity exercise. It is a graph, and the graph was usually drawn by somebody who has left.

So the discipline is this. A pipeline that mints a credential has a written reason for the grant, a named owner and a trigger list, and the mint leaves a record somewhere the team watching identity can see. A pipeline that meets those three conditions is governable. One that does not is an identity issuer with no owner, running on a schedule, on a runner, with a credential it made itself.

A pipeline is not a place where credentials are kept. It is a place where credentials are made, and a mint nobody witnessed is a grant nobody can take back.

---

This essay continues the identity thread — [Purple Teaming Your Identity Environment](/essays/purple-teaming-your-identity-environment/), [Containing a Credential-Driven Intrusion](/essays/containing-a-credential-driven-intrusion/), [Purple Teaming a PCI Environment](/essays/purple-teaming-a-pci-environment/), [Quarterly Cadence](/essays/quarterly-identity-purple-team-cadence/), [The Joins Nobody Owns](/essays/the-joins-nobody-owns/), [The Principals That Never Log In](/essays/the-principals-that-never-log-in/), [The Principals Nobody Watches](/essays/the-principals-nobody-watches/) — and delivers the piece the last one promised: the place where credentials are minted rather than counted. The next essay in this thread will move from where they are minted to where they land: the artefacts the pipeline signs, the registries it pushes them to, and the deploy-time identities that consume them, because a registry nobody audits is a grant with no expiry.
