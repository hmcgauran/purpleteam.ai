#!/usr/bin/env bash
# scripts/weekly-publish-monitor.sh
#
# Cron monitor gate for purpleteam.ai. Cheap, no LLM.
#
# Reports which branch weekly-publish.sh would take on this tick, so the agent
# sleeps only when there is genuinely nothing to do.
#
# ---------------------------------------------------------------------------
# WHY THIS FILE CHANGED (2026-11-25)
#
# The old version compared two dates:
#     SCHED_DATE = max(publishDate) where publishDate <= today and approved
#     LIVE_DATE  = publishDate of the newest essay on the live homepage
# and reported MATCH when they were equal.
#
# That comparison cannot see an exhausted queue. Once every approved post has
# a publishDate in the past, SCHED_DATE freezes at the last published date and
# LIVE_DATE matches it forever, so the monitor reports MATCH every week. The
# output bytes never change, so the scheduler's hash gate treats the tick as
# "no change" and never wakes the agent. weekly-publish.sh never runs, so it
# never mints the next stub, so the queue stays empty, so the monitor keeps
# reporting MATCH. That is the deadlock that skipped the 2026-11-19 slot, and
# it would have skipped 2026-11-26 the same way.
#
# The fix: mirror the publish script's own decision instead of comparing
# dates. The script has four branches, and the monitor reports the same one:
#
#   BUMPED       - candidate ready and due today, body is real
#   SCHEDULED    - candidate dated in the future, body is real
#   STUB_PENDING - candidate exists, body is still the placeholder
#   MINT_STUB    - no candidate at all, queue exhausted
#
# The branch logic lives in scripts/publish-branch.js, which both this monitor
# and weekly-publish.sh load, so the two cannot drift apart.
# ---------------------------------------------------------------------------

set -e

PROJ="${PURPLETEAM_HOME:-/Users/hughmcgauran/.openclaw/workspace/purpleteam.ai}"
if [ ! -d "$PROJ" ]; then
  echo "FAIL: PURPLETEAM_HOME does not exist: $PROJ" >&2
  exit 2
fi
export PROJ

RESULT="$(node -e '
const fs = require("fs");
const path = require("path");
const https = require("https");

const proj = process.env.PROJ;
const schedPath = path.join(proj, "strategy", "PUBLISH-SCHEDULE.json");
const sched = JSON.parse(fs.readFileSync(schedPath, "utf8"));

// Local calendar date, matching the publish script (date +%Y-%m-%d). The
// scheduler fires this at 09:00 local, so the two must agree exactly.
function localDate(d) {
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, "0");
  const day = String(d.getDate()).padStart(2, "0");
  return y + "-" + m + "-" + day;
}
// Honour TODAY when set so the monitor can be tested and can never disagree
// with the publish script about which day it is.
const today = process.env.TODAY || localDate(new Date());

const branch = require(path.join(proj, "scripts", "publish-branch.js"));
const decision = branch.decide(sched, proj, today);

// --- What the SCHEDULE says should be live today.
const due = sched.posts
  .filter(function (p) { return p.approved && p.publishDate <= today; })
  .map(function (p) { return p.publishDate; })
  .sort();
const schedDate = due.length ? due[due.length - 1] : "NONE";

// --- Map both the schedule filename and the post real permalink slug to its
// publishDate. The homepage links real slugs while the schedule stores
// tbd-essay-NN.md filenames, so a filename-only map resolves to NONE forever
// and the monitor never settles.
const bySlug = {};
for (const p of sched.posts) {
  bySlug[p.file.replace(/\.md$/, "")] = p.publishDate;
  const slug = branch.slugOf(proj, p.file);
  if (slug) bySlug[slug] = p.publishDate;
}

// --- Slots queued for a future Thursday that still have no real body. If any
// exist, the agent has a body to write this week, so the monitor must not
// sleep even when the primary branch looks like "nothing to do".
const pendingPreviews = sched.posts
  .filter(function (p) { return p.approved && p.publishDate > today; })
  .filter(function (p) { return branch.bodyOf(proj, p.file) === null; })
  .map(function (p) { return p.id; });

// --- What the LIVE SITE shows as its newest essay.
function fetchHtml(url) {
  return new Promise(function (resolve, reject) {
    const req = https.get(url, { timeout: 12000 }, function (res) {
      let body = "";
      res.on("data", function (d) { body += d; });
      res.on("end", function () { resolve(body); });
    });
    req.on("error", reject);
    req.on("timeout", function () { req.destroy(new Error("timeout")); });
  });
}

(async function () {
  // The live site is a network call, so it can time out. A single failed
  // lookup would change the output bytes and make this hash-gated monitor
  // report a spurious change - or mask a real one. Retry, and report an
  // unknown lookup the same way every time.
  let liveDate = "NONE";
  for (let attempt = 0; attempt < 3 && liveDate === "NONE"; attempt++) {
    try {
      const html = await fetchHtml("https://purpleteam.ai/");
      const m = html.match(/href="\/(?:essays)\/([^\/]+)\//);
      if (m) liveDate = bySlug[m[1]] || "NONE";
    } catch (e) {
      liveDate = "NONE";
    }
  }
  const drift = schedDate !== liveDate ? "DRIFT" : "IN-SYNC";
  const out = [decision.action, decision.target, drift,
               "schedule=" + schedDate, "live=" + liveDate].join(" ");

  // Sleep only when there is genuinely nothing to do:
  //   SCHEDULED  - a seeded-ahead post with a real body, not due until its date
  //   BUMPED + IN-SYNC - already published, the live site agrees
  // Everything else is agent work: mint the stub, write the body, or publish.
  const sleep = pendingPreviews.length === 0 &&
                ((decision.action === "SCHEDULED") ||
                 (decision.action === "BUMPED" && drift === "IN-SYNC"));
  const pending = pendingPreviews.length ? " pending=" + pendingPreviews.join(",") : "";

  // The scheduler suppresses an agent run when the monitor output is byte-identical
  // to the previous tick. A weekly cron that keeps reporting the same pending
  // work would therefore be silenced after one tick and never get another
  // chance to do it - the same deadlock in a different form. So whenever there
  // is work to do, the output carries the current date: it stays deterministic
  // for a given day (no timestamps, no run-time jitter) but changes from tick
  // to tick, which is exactly the "something changed" signal the scheduler
  // needs. A tick with nothing to do keeps a byte-stable output and sleeps.
  const stamp = sleep ? "" : " today=" + today;
  process.stdout.write((sleep ? "MATCH " : "DIFF ") + out + pending + stamp);
})();
')"

echo "$RESULT"
