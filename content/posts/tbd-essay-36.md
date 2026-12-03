---
title: "Where the Credentials Land: Artefact Registries, Signing, and the Identities That Consume Them"
slug: "where-the-credentials-land"
date: 2026-12-10
tags:
  - "Purple Teaming"
  - "Identity"
  - "Detection Engineering"
  - "Programme Operations"
  - post
author: Hugh McGauran
excerpt: "The last essay promised the piece on where credentials are minted. This one picks up the other end of that chain: the registries the artefacts land in, the identities that publish and pull them, and why a signed artefact nobody re-pins is still an unverified one."
layout: layouts/post.njk
permalink: /essays/where-the-credentials-land/
---

The last essay in this thread ended by promising the next one would move from where credentials are minted to where they land: the artefacts the pipeline signs, the registries it pushes them to, and the deploy-time identities that consume them. This is that essay.

The pipeline was the factory. The registry is the warehouse, and the warehouse has the same problem the factory had, one stage further along. A credential issued by a pipeline is visible in the logs of the thing it was issued to. An artefact pushed to a registry is visible only as a name, and a name is a promise rather than a fact. The question this thread keeps arriving at — who holds the grant, what does it reach, who reviews it — does not have a clean answer for a registry, because a registry does not hold grants so much as dispense them to whoever asks.

## What a registry actually is

An artefact registry is a credential store with a package-shaped interface. Underneath the familiar verbs — push, pull, tag, delete — there are three roles and three sets of grants, and they are usually administered as one.

The publisher pushes. That is a write grant against a namespace, and in most organisations it is issued to a workload identity in the cloud or a token in the CI system, not to a person. The consumer pulls. That is a read grant against a namespace or a repository, and it is issued to whatever runs the workload — a cluster, a batch job, a notebook, a training pipeline. And the resolver, the third role, is the part nobody thinks about: the thing that maps a name to a piece of content. When a consumer asks for `weights:latest`, something decides that `latest` means a particular digest, and that decision is made by a mutable pointer whose current value is a fact about the moment of the pull and not about the artefact the consumer believes it is getting.

The grants are not the problem. The grants are auditable in principle and mostly are not audited in practice. The problem is that the registry holds identity on one side and content on the other, and the join between them — who pushed this digest, who pulled it, and what the consumer did with it — is not a thing the registry is usually asked to answer, because nothing in the normal workflow requires it.

So the registry is where a grant becomes a supply chain. A pipeline's output is an input to something else, and somewhere between the two there is an artefact whose provenance is asserted by a name.

## The emulation moves

Purple teaming a registry has the same shape as purple teaming the pipeline, and the same rule: the artefact is metronomic, so the emulation does not try to make it behave strangely. It tries to change one thing that is not about its behaviour.

Five moves do this work.

**Change the artefact, keep the name.** Push different content to a tag the consumer already resolves. Nothing about the pull is unusual: the name resolves, the content arrives, the consumer runs it. The only difference is that the digest behind the name has changed, and if nothing at the consumer records the digest it received, there is no event anywhere that this happened. This is the move that matters, and it works on any registry where a tag is mutable, which is most of them.

**Change the name.** Publish the artefact under a new tag or namespace that a consumer resolves by pattern rather than by exact reference — a floating version, a `release-` prefix, a wildcard in a dependency file. The content is unchanged and still legitimate. What changed is which artefact the consumer is entitled to believe it got.

**Change the reader.** A pull grant against a namespace is usually far wider than the job needs. A training pipeline that needs forty artefacts from a namespace with six thousand in it holds a read grant over all six thousand, and the question nobody asks is when that grant was last narrowed.

**Change the publisher.** The write grant sits with a workload identity, and the workload identity is the pipeline. The exercise is to take the publisher's grant and ask what else it can reach — other namespaces, other repositories, other registries — and to check whether the answer is written down anywhere a reviewer would look.

**And then run the null emulation.** Pull every artefact the production workloads consume, using the exact same names and grants they use, and ask what verifies. Not what could verify — what actually checks the digest, checks a signature, checks an attestation, and records the result. If nothing does, then a swapped artefact is indistinguishable from a correct one, and the detection capability you believe you have is a belief rather than a control.

## The case where the artefact nobody checked was the one that shipped

This draws on work with mid-sized enterprises and managed-service providers across regulated and unregulated environments — the specifics are composite, because the customers are not the lesson and the pattern is.

A research university: about 12,000 students, 1,300 central IT staff, and a machine-learning group of roughly nine hundred researchers who had built an internal platform over three years to move models from a workstation to a shared evaluation environment. Four registries: two container registries for services, an internal model-weight registry, and a package mirror standing in for the public ones. The platform team of twenty-two ran the pipelines that pushed the artefacts and the workloads that pulled them.

The inventory, once somebody joined it, was this. 6,100 artefacts pulled by production workloads in a ninety-day window, 1,940 by training pipelines, 4,100 by research notebooks that were never meant to be governed at all. Of the production pulls, 78% resolved a mutable tag. 22% resolved a digest. Of the training pulls, 12% resolved a digest. Of the research pulls, 4% did, and the researchers who used the other 96% did not know that a tag was a pointer.

Against that, the publishing side: 4% of pushes carried a signature, and none of the signatures were checked at pull time. The registry logged every push and every pull with timestamps, an actor string and a digest, and it had been logging them for two years. Nobody had ever joined the two logs.

The exercise found the thing it was going to find early, and it found it through the least dramatic move. A research notebook resolved a weight file by the tag `eval-2026-11`. A researcher had re-pushed that tag after a hyperparameter sweep, with retrained weights and the same filename. Every evaluation that ran against `eval-2026-11` in the following eleven weeks used the new weights. The results tables recorded model identifiers, not digests, so the tables were internally consistent and quietly wrong. It surfaced during a reproducibility check — somebody re-ran an old evaluation from its recorded configuration and got a different number, and the difference turned out to be eleven weeks of results that had been computed against a different artefact than the one they claimed.

The change-the-artefact move produced the same answer more directly. A weight file was pushed to a tag that twenty production evaluation jobs resolved on their next scheduled run. No alert fired, because the pull was expected, the namespace was correct, the token was valid, and the digest was the only thing that had changed. The registry's logs recorded the push with a different digest than the pulls that followed it, and the join that would have caught it was a single query nobody had written.

The change-the-reader move was worse than expected on the write side and better on the read side. The evaluation platform's publisher identity held write grants across three of the four registries, two of which had nothing to do with the model platform, because the identity was provisioned once for the first project and every project since inherited it. On the read side, the training scheduler held read grants over the whole weight namespace — 6,100 artefacts — for jobs that needed forty.

## The three numbers

Three numbers describe whether an artefact supply chain is governed or merely running.

The first is the share of production pulls that resolve an immutable digest rather than a mutable tag. Not the share of artefacts that were signed, which is a number about the publisher, but the share of consumptions that were pinned at the moment they happened. At the university it was 22%. It was 94% after the work, and the 6% that remained were consumers that genuinely needed a floating pointer, which was a decision someone made deliberately rather than by default.

The second is the age of the oldest production consumer that resolves a tag. Not the oldest artefact — old artefacts are cheap — but the longest any single workload had been resolving a name rather than a digest. It was two years and five months, which was the age of the evaluation platform itself. It became three months.

The third is time-to-detect for a substituted artefact: from the push of a digest that differs from the one the consumer was recorded as pulling, to an analyst holding artefact, publisher, consumer and runtime joined. It was not eleven weeks — eleven weeks was how long it took a person to notice by accident. The detection time was infinite, because no comparison existed to make. It became twenty-six minutes, because the join was a diff between two logs that had been written all along.

A fourth measurement completes the set, and it is the house measure rather than a new one: paths to Tier Zero, counted from the identities that can pull an artefact and then execute what they pulled, measured against the actual joins. It was 2,900 before the remediation work and 410 after. The 410 that remained were the deploy and evaluation identities with a real reason to exist, each of them with a named owner and a digest-pinned consumer list, which was the first time either had been true of anything in this population.

## What a governed registry looks like

A governed registry is not one with signing switched on. Signing tells you which key signed a blob. It does not tell you that the blob is the one your pipeline built from your source, and it does not tell you what ran it. What a governed registry has is three things written down, and they are the ones the emulation needed.

It has immutable consumption: the digest, not the name, is what the consumer resolves, and the registry records the digest that was actually pulled. It has publisher identity mapped to an owner: the write grant resolves to a pipeline, the pipeline resolves to a named team, and the answer is queryable without asking anybody. And it has a record of what was consumed — the digest log, retained long enough to answer a question about a run from last year, which is a longer retention than most artefact logs carry.

The verification has to happen at the point of consumption, which is the part that gets designed at the registry and lost in the client. A signature verified at push time proves the artefact was signed when it was stored. It says nothing about whether the consumer took the signed artefact, and it says nothing about whether the signature was verified by the thing that executed the code. The control that matters is a check at the pull, at the runtime, with the digest compared against a digest the consumer recorded, and a failure that stops the job rather than a warning in a log nobody reads.

The numbers moved like this. Digest-pinned production pulls went from 22% to 94%. The oldest tag-resolving consumer went from two years and five months to three months. Time-to-detect went from infinite to twenty-six minutes. Paths to Tier Zero went from 2,900 to 410.

## The discipline that makes the registry countable

The exercise that emulates a credential-driven intrusion with human principals will never tell you whether your artefacts are governed, for the reason the last essay gave: the population holding the privilege was never in scope, and scope is built from the people in the model. The registry has to be brought into the model deliberately, which means it has to be joined deliberately — the push log to the publisher identity to the pipeline definition, the pull log to the consumer to the runtime identity, and the two to each other on the digest.

Those joins are unglamorous and they are the same joins as the last two essays, which is the point of a thread. The registry work is where the identity work stops being a list of accounts and becomes a chain of custody, and it is unglamorous in exactly the way that the previous two joins were: somebody has to decide to keep the logs long enough, decide to keep them joined, and decide that the answer to "who pulled this" is worth an afternoon of building.

So the discipline is this. An artefact that is consumed is consumed by digest, from a publisher whose owner is written down, into a record that survives longer than the curiosity that prompted the question. A registry that meets those three conditions is governable. A registry that does not is a place where names are exchanged for content, and nobody can say afterwards what actually ran.

Nothing in an artefact describes itself. Every fact you want about it — who built it, what it is, who consumed it — lives in a join you have to go and make, and a join nobody made is a fact nobody has.

---

This essay continues the identity thread — [Purple Teaming Your Identity Environment](/essays/purple-teaming-your-identity-environment/), [Containing a Credential-Driven Intrusion](/essays/containing-a-credential-driven-intrusion/), [Purple Teaming a PCI Environment](/essays/purple-teaming-a-pci-environment/), [Quarterly Cadence](/essays/quarterly-identity-purple-team-cadence/), [The Joins Nobody Owns](/essays/the-joins-nobody-owns/), [The Principals That Never Log In](/essays/the-principals-that-never-log-in/), [The Principals Nobody Watches](/essays/the-principals-nobody-watches/), [Where the Credentials Are Minted](/essays/where-the-credentials-are-minted/) — and delivers the second half of what the last one promised: the registries the artefacts land in and the identities that publish and pull them. The next essay in this thread moves from the artefacts to the things that execute them: the deploy-time identity, the runtime that runs what the pipeline built, and the part of the chain where nothing was signed by anyone because nothing was built by your pipeline at all.
