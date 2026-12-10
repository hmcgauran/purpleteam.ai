---
title: "Where the Artefact Runs: Deploy-Time Identities and the Chain Nobody Signed"
slug: "where-the-artefact-runs"
date: 2026-12-17
tags:
  - "Purple Teaming"
  - "Identity"
  - "Detection Engineering"
  - "Programme Operations"
  - post
author: Hugh McGauran
excerpt: "The last essay promised the piece on where artefacts land. This one moves to the other end of the chain: the identity that executes them, the runtime that starts what the pipeline built, and the code in the deployment that nobody signed because nobody built it."
layout: layouts/post.njk
permalink: /essays/where-the-artefact-runs/
---

The last essay in this thread ended by promising the next one would move from the artefacts to the things that execute them: the deploy-time identity, the runtime that starts what the pipeline built, and the part of the chain where nothing was signed by anyone because nothing was built by your pipeline at all. This is that essay.

The registry was the warehouse. The runtime is the loading dock, and the loading dock has a property the warehouse did not: it is the last point where a decision can still be made about what happens next, and it makes that decision on behalf of a subject that is usually nobody in particular. A signed artefact sitting in a registry is inert. The moment a scheduler admits it, an identity binds to it, a node pulls it, an init container runs, and the code that executes is a composite of things your pipeline never touched. The question this thread keeps arriving at — who holds the grant, what does it reach, who reviews it — gets its sharpest form here, because at the runtime the grant and the artefact are two different objects, held by two different systems, joined by nothing.

## What a deploy-time identity actually is

Three identities are involved in running one workload, and the habit of calling them one thing is where most of this goes wrong.

The fetch identity pulls the artefact. It is the identity the runtime presents to the registry to get bytes, and it is usually a node identity or a service account holding a read grant on a namespace. The execution identity is what the workload runs as: the service account, the managed identity, the runtime profile the scheduler binds at admission. The admission identity is the one the control plane uses to decide the workload may exist at all — the controller, the policy engine, the cluster's own role.

None of these is the publisher from the last essay, and the signature on the artefact speaks to none of them. A signed artefact proves a publisher signed some bytes. It says nothing about which identity fetched them, which identity they ran as, or which policy allowed the admission. Those three answers live in three systems — the registry audit log, the runtime's own logs, the admission logs — and the join between them is the same kind of join the last two essays were about, only now the objects are running.

## The emulation moves

Purple teaming a runtime follows the same rule as every emulation in this thread: do not make the machine behave strangely, because a machine behaving strangely is already an alert. Change one thing that is not about its behaviour.

**Change the identity that executes, keep the artefact.** Run the same signed artefact under a different execution identity — a different service account, a different runtime role, a federated token issued to another cluster. Nothing about the artefact changes, no digest differs, no signature fails, and the code that runs is the code that was reviewed. What changed is the grant underneath it. If the artefact is compromised in a way the signature cannot catch, this is the move that finds out how far the compromise can reach.

**Change where the runtime puts it.** Admit the same artefact to a different node, a different namespace, a different cluster, a different tenant. The code is identical and the context is not: the secrets it can read, the network it can reach, the metadata service it can call, the volumes mounted into it.

**Change what the runtime loads underneath the artefact.** The base image, the entrypoint, the init container, the sidecar, the configuration bundle fetched at boot, the library mounted from a shared volume. The artefact you signed is a layer in a composite, and the composite is assembled at runtime by something that is usually not your pipeline and is not signed by anyone you know.

**Change the fetch grant.** Take the fetch identity and ask what else it can pull, whether the pull is by digest or by whatever the manifest says, and whether resolution happens at the node or at admission. A fetch grant scoped to one repository is a grant; one scoped to a registry that hosts every other team's repositories is a different thing wearing the same name.

**And then run the null emulation.** Start the legitimate workload, unchanged, and ask what records what actually ran. Not what could record it — what does. Which digest was pulled, which identity it ran as, which node it landed on, which policy admitted it. If the answer to any of those is a dashboard nobody queries, then every move above is invisible, because the baseline was never visible either.

## The case where the thing that ran was not the thing that was signed

This draws on work with mid-sized enterprises and managed-service providers across regulated and unregulated environments — the specifics are composite, because the customers are not the lesson and the pattern is.

An online pharmacy: 6,200 staff, two distribution centres, and a storefront and fulfilment platform rebuilt twice in four years, the second rebuild landing on three Kubernetes estates — two on-premises clusters in its own data centres and one managed cluster for the storefront. A platform team of thirty-four ran the deployments, the registries and the admission policies. The previous rebuild had left the third estate with its own tooling and its own conventions, and nobody had reconciled them.

The inventory, once somebody joined the runtime logs to the admission logs, was this. 480 production workloads across the three estates. 61 distinct execution identities. 71% of workloads ran under an execution identity that traced back, when followed, to a federated token issued to a person — a leftover from the migration where engineers deployed from their own accounts and the platform later took over the pipelines but not the identities. Two of those tokens belonged to engineers who had left the company. 44 workloads ran a base image resolved by a floating tag rather than a digest, so the digest that executed was never the digest anyone reviewed at admission. And nine workloads had an init container that fetched a configuration bundle over HTTPS from a vendor's CDN at start-up — a code path inside a signed deployment that no signature covered, because the bundle was not part of the artefact.

The null emulation produced the rest. Thirty legitimate workloads were started, unchanged, across the three estates. Twenty-eight produced no admission record carrying a running digest: the controller recorded the requested image, not the digest it resolved to. Eleven produced no execution-identity record at all, because two of the estates had admission logging disabled for performance reasons and the third had it only for the namespaces the platform team owned. Not one produced an alert, a case, or a dashboard entry.

The move that changed the remediation plan was changing the identity that executes. The same signed artefact, admitted under an execution identity belonging to another team's namespace, was able to read a secret the artefact's own team could not read. Nothing in the artefact was wrong and no signature was invalid. The finding was that the signature had been treated as the end of the trust chain when it is the middle of it. The second finding came from changing what the runtime loads underneath: an init container in the storefront estate was fetching a bundle whose URL was resolved from a configuration value another team's pipeline could set, so the vendor's CDN was in effect a mutable dependency that no review covered.

The third finding was about time. Admission logs were retained for thirty days on two of the three estates while the audit logs on the third kept four hundred days, so "what was admitted to this cluster in February" was answerable on one estate and unanswerable on the others, and nobody knew which estate an incident had happened on until they did.

## The three numbers

Three numbers describe whether a runtime population is governed or merely running.

The first is the share of production workloads whose running image digest is recorded at admission — not the share of images that were signed, which is a number about the publisher, but the share of admissions where the digest that actually started is written down next to the request that produced it. At the pharmacy it was 18%. It was 91% after the work, and the 9% that remained were workloads whose runtime genuinely resolves a floating reference, for a reason somebody had written down.

The second is the age of the longest-running workload still executing under an identity that traces back to a departed person's token. It was two years and seven months, longer than the platform team had existed in its current form. It became eleven days: a leaver's grace window plus a rollout.

The third is time-to-detect for a workload running something nobody signed: from the moment an unpinned base image resolved to a changed digest, to an analyst holding artefact, admission record and execution identity joined. It was forty-one days, and the forty-one days was somebody noticing a behavioural difference by hand. The detection time was not forty-one days. It was infinite, because no comparison existed to make. It became nineteen minutes, because the comparison was a diff between a log that recorded the request and a log that recorded the result.

A fourth measurement completes the set, and it is the house measure: paths to Tier Zero, counted from the execution identities that ran production workloads, through what they reached, to the resources that cannot be reached from anywhere else. It was 1,340 before the remediation work and 96 after. The 96 that remained were the workload identities with a real reason to reach the certificate service or the deployment controller, each of them with a named owner and a written reason — the first time either had been true of anything in this population.

## What a governed runtime looks like

A governed runtime is not one with admission control switched on, and it is not one with signed artefacts. Both of those are properties of the ecosystem the runtime sits in. What a governed runtime has is three things written down, and they are the ones the emulation needed.

It has an execution identity that is not a person. Not a service account named after a person, and not a federated token issued to one. The workload runs as something created for the workload, rotated on a schedule that belongs to the workload, and requiring nobody to be present to renew.

It has the artefact it runs pinned at admission and recorded as it started. The digest that executes is written down next to the request that produced it, which turns the comparison between what was reviewed and what ran into a join rather than an act of memory.

And it has a record of what executed that outlives the curiosity that prompted the question. Admission logs, runtime logs and registry audit logs retained for the same period and joined on the same identifiers, so that "which identity ran this, and what did it run" has an answer that does not depend on a vendor's CDN still serving the same bytes.

The verification belongs at admission, because admission is the last moment a decision can still be refused. By the time a workload is running, the checks that matter either happened or did not, and the ones that did not are the ones nobody is watching. An admission policy that evaluates a request without writing down the digest it resolved is an engine, not a control. The record turns the decision into something you can review a year later.

The numbers moved like this. Digest-at-admission coverage went from 18% to 91%. The longest-running person-derived execution identity went from two years and seven months to eleven days. Time-to-detect went from no detection to nineteen minutes. Paths to Tier Zero went from 1,340 to 96.

## The discipline that makes the runtime countable

The exercise that emulates a credential-driven intrusion with human principals will never tell you whether your runtime is governed, for the reason the last two essays gave: the population holding the privilege was never in scope, and scope is built from the people in the model. The runtime has to be brought into the model deliberately, which means the admission logs have to be joined deliberately — to the execution identity, to the artefact digest, to the node, to the registry fetch log — and the vendor's CDN has to sit inside that join rather than be assumed away.

Those joins are unglamorous and they are the same joins as the last three essays, which is the point of a thread. The runtime is where identity work stops being about accounts and becomes about what ran, and it is unglamorous in exactly the way the previous joins were: somebody has to decide to keep the admission logs as long as the audit logs, decide to write the resolved digest down next to the request, and decide that the answer to "what actually started on that node" is worth an afternoon of building.

So the discipline is this. A workload that runs is admitted against a pinned digest, executes under an identity created for the workload, and leaves a record that survives longer than the question that prompted the search. A runtime that meets those three conditions is governable. A runtime that does not is a place where signed code meets unsigned state, and nobody can say afterwards what ran.

---

This essay continues the identity thread — [Purple Teaming Your Identity Environment](/essays/purple-teaming-your-identity-environment/), [Containing a Credential-Driven Intrusion](/essays/containing-a-credential-driven-intrusion/), [Purple Teaming a PCI Environment](/essays/purple-teaming-a-pci-environment/), [Quarterly Cadence](/essays/quarterly-identity-purple-team-cadence/), [The Joins Nobody Owns](/essays/the-joins-nobody-owns/), [The Principals That Never Log In](/essays/the-principals-that-never-log-in/), [The Principals Nobody Watches](/essays/the-principals-nobody-watches/), [Where the Credentials Are Minted](/essays/where-the-credentials-are-minted/), [Where the Credentials Land](/essays/where-the-credentials-land/) — and delivers what the last one promised: the identity that executes, the runtime that starts it, and the parts of the chain that nobody signed because nobody built them. The next essay in this thread moves from the identities your systems use to the identities you do not own: the engineers, break-glass accounts and service principals a provider holds inside your environment, and what it takes to govern access you cannot revoke.
