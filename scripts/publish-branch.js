// scripts/publish-branch.js
//
// The publish pipeline's branch logic, shared by weekly-publish.sh and
// weekly-publish-monitor.sh so the two cannot disagree about which post is
// next or whether its body is real.
//
// A fetched document is not a reviewed document; here the equivalent is that a
// scheduled post is not a written post. Every branch decision turns on
// whether a post has a real body, so that test lives here once.

const fs = require("fs");
const path = require("path");

// The body a freshly minted stub carries. Anything matching it still owes a
// real body.
const PLACEHOLDER = "*placeholder. body to be written before";

// The body of a post, or null when it still needs writing - either the
// placeholder or a missing file.
function bodyOf(proj, file) {
  let src;
  try {
    src = fs.readFileSync(path.join(proj, "content", "posts", file), "utf8");
  } catch (e) {
    return null;
  }
  const fmStart = src.indexOf("---") + 3;
  const fmEnd = src.indexOf("\n---", fmStart);
  const body = fmEnd >= 0 ? src.slice(fmEnd + 4) : "";
  const norm = body.replace(/\s+/g, " ").trim().toLowerCase();
  return norm.startsWith(PLACEHOLDER) ? null : body;
}

// The published slug of a post, from its frontmatter permalink.
function slugOf(proj, file) {
  let src;
  try {
    src = fs.readFileSync(path.join(proj, "content", "posts", file), "utf8");
  } catch (e) {
    return null;
  }
  const m = src.match(/^permalink:\s*\/essays\/([^\/]+)\//m);
  return m ? m[1] : null;
}

// The next-up post: the earliest approved one dated today or later.
function candidates(sched, today) {
  return sched.posts
    .filter(function (p) { return p.approved && p.publishDate >= today; })
    .sort(function (a, b) { return a.publishDate.localeCompare(b.publishDate); });
}

// Which branch the publish script would take.
//
//   BUMPED       due today, body is real - publish it
//   SCHEDULED    dated in the future, body is real - commit as a preview
//   STUB_PENDING body is still the placeholder - the agent must write it
//   MINT_STUB    no candidate at all - the queue is exhausted
//
// Pure: it never writes. The caller decides what to do with the answer.
function decide(sched, proj, today) {
  const next = candidates(sched, today);
  if (!next.length) {
    const n = Math.max.apply(null, sched.posts.map(function (p) { return p.number; })) + 1;
    return { action: "MINT_STUB", id: "post-" + n, date: null, file: "tbd-essay-" + n + ".md" };
  }
  const p = next[0];
  if (bodyOf(proj, p.file) === null) {
    return { action: "STUB_PENDING", id: p.id, date: p.publishDate, file: p.file };
  }
  if (p.publishDate > today) {
    return { action: "SCHEDULED", id: p.id, date: p.publishDate, file: p.file };
  }
  return { action: "BUMPED", id: p.id, date: p.publishDate, file: p.file };
}

module.exports = { PLACEHOLDER, bodyOf, slugOf, candidates, decide };
