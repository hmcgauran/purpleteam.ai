#!/usr/bin/env bash
# scripts/weekly-publish.sh
#
# Weekly publish gate for purpleteam.ai.
#
# Cron schedule: 0 9 * * 4 (Thursday 09:00).
#
# One decision, four outcomes:
#   BUMPED       due today - bump publishDate + frontmatter date to today,
#                build, commit, push, verify the live URL.
#   SCHEDULED    dated in the future with a real body - commit it as a preview
#                (on disk, built, reviewable) but do NOT publish it early. It
#                publishes on its own date.
#   STUB_PENDING body is still the auto-generated placeholder.
#   MINT_STUB    queue exhausted - mint a stub for the following Thursday so
#                the next week is never skipped.
#
# Publishing consumes the queue, so every publish mints the next slot. Without
# that the queue drains, the monitor reports MATCH forever, and weekly slots get
# skipped - the deadlock that skipped 2026-11-19.
#
# Contract with the cron agent: exactly one "Action: ACTION | id | date | file"
# line on stdout, plus optional PENDING_PREVIEW and NEXT_STUB lines. Helpers
# write to files, never to stdout.
#
# Cron env: HOME, USER, optionally TODAY (for testing) and PURPLETEAM_HOME.

set -euo pipefail

PROJ="${PURPLETEAM_HOME:-/Users/hughmcgauran/.openclaw/workspace/purpleteam.ai}"
# A stale PURPLETEAM_HOME pointing at a directory that no longer exists must
# fail loudly here, not silently fall back to the real repo.
if [ ! -d "$PROJ" ]; then
  echo "FAIL: PURPLETEAM_HOME does not exist: $PROJ" >&2
  exit 2
fi
cd "$PROJ" || { echo "FAIL: could not cd to $PROJ"; exit 2; }

TODAY="${TODAY:-$(date +%Y-%m-%d)}"
export TODAY PROJ
# The next slot is the Thursday strictly after TODAY. Derive it from TODAY, not
# from the wall clock, so a stub minted on publish day lands on the following
# Thursday rather than colliding with the post being published.
NEXT_THU="$(python3 -c "
import datetime, os
t = datetime.date.fromisoformat(os.environ.get('TODAY') or datetime.date.today().isoformat())
d = t + datetime.timedelta((3 - t.weekday()) % 7 or 7)
print(d.isoformat())
" 2>/dev/null || date -v+7d +%Y-%m-%d 2>/dev/null || echo "$TODAY")"
export NEXT_THU

echo "Today: $TODAY"
echo "Next Thursday: $NEXT_THU"
echo "Project: $PROJ"

WORK="$(mktemp -t pt-publish-XXXXXX)"
NEXTFILE="$(mktemp -t pt-nextstub-XXXXXX)"
PREVIEWFILE="$(mktemp -t pt-preview-XXXXXX)"
REALFILE="$(mktemp -t pt-real-XXXXXX)"
trap 'rm -f "$WORK" "$NEXTFILE" "$PREVIEWFILE" "$REALFILE"' EXIT
export WORK NEXTFILE PREVIEWFILE REALFILE

# ---------------------------------------------------------------------------
# Step 1: decide the action, and report the slots the agent still owes a body.
#
# The decision and the preview scan share one pass over the schedule and one
# definition of "real body", so the two can never disagree about a post.
#
# Also keeps pre-deploy.sh's expected-URL list in step with the essays: the
# published slug lives in the frontmatter, and a page is built for every post
# file with a real body, so every such slug must be listed.
# ---------------------------------------------------------------------------
node -e '
const fs = require("fs");
const path = require("path");
const proj = process.env.PROJ;
const today = process.env.TODAY;
const nextThu = process.env.NEXT_THU;
const schedPath = path.join(proj, "strategy", "PUBLISH-SCHEDULE.json");
const sched = JSON.parse(fs.readFileSync(schedPath, "utf8"));
const branch = require(path.join(proj, "scripts", "publish-branch.js"));

// Every post file with a real body. A page is built for each, so each slug
// belongs in the expected-URL list; a placeholder stub does not, and its slug
// is not a published URL.
const real = fs.readdirSync(path.join(proj, "content", "posts"))
  .filter(function (f) { return f.endsWith(".md") && branch.bodyOf(proj, f) !== null; });
// The trailing newline matters: `while read` drops a final line that has no
// newline, which silently skipped the last post and the last pending slot.
fs.writeFileSync(process.env.REALFILE, real.length ? real.join("\n") + "\n" : "");

// Slots queued for a future Thursday that still owe a body.
const pending = sched.posts
  .filter(function (p) { return p.approved && p.publishDate > today; })
  .filter(function (p) { return branch.bodyOf(proj, p.file) === null; })
  .map(function (p) { return ["PENDING_PREVIEW", p.id, p.publishDate, p.file].join(" "); });
fs.writeFileSync(process.env.PREVIEWFILE, pending.length ? pending.join("\n") + "\n" : "");

// Keep pre-deploy.sh expected-URL list in step with the essays.
//
// The list must hold exactly the slugs the build produces: one per post file
// with a real body. That means adding a missing slug AND dropping a stale one
// - a renamed post leaves its old slug behind, and the gate then hard-fails on
// a URL that no longer exists.
//
// Entries are replaced in place, never removed and re-appended: several posts
// are stored under their real slug as the filename, so removing an entry and
// re-adding it moved it to the end of the array and reordered the whole list.
function syncExpectedUrls() {
  const pdPath = path.join(proj, "scripts", "pre-deploy.sh");
  const lines = fs.readFileSync(pdPath, "utf8").split("\n");

  const wanted = new Set();
  for (const file of real) {
    const slug = branch.slugOf(proj, file);
    if (slug) wanted.add(slug);
  }
  const slugOfEntry = function (line) {
    const m = line.match(/^\s*"(essays\/[^\/]+)\/"\s*$/);
    return m ? m[1].replace(/^essays\//, "") : null;
  };

  // Drop entries no post produces any more, keeping the order of the rest.
  const kept = lines.filter(function (line) {
    const slug = slugOfEntry(line);
    return slug === null || wanted.has(slug);
  });

  // Add any slug the list is missing, at the end, where new essays belong.
  const present = new Set(kept.map(slugOfEntry).filter(Boolean));
  for (const file of real) {
    const slug = branch.slugOf(proj, file);
    if (!slug || present.has(slug)) continue;
    present.add(slug);
    const close = kept.findIndex(function (l) { return l.trim() === ")"; });
    if (close >= 0) kept.splice(close, 0, "  \"essays/" + slug + "/\"");
  }

  if (kept.join("\n") !== lines.join("\n")) {
    fs.writeFileSync(pdPath, kept.join("\n"));
  }
}

const decision = branch.decide(sched, proj, today);
if (decision.action === "BUMPED") {
  // Due today: bump the schedule date to today.
  const p = sched.posts.filter(function (x) { return x.id === decision.id; })[0];
  p.publishDate = today;
  fs.writeFileSync(schedPath, JSON.stringify(sched, null, 2) + "\n");
}
if (decision.action === "BUMPED" || decision.action === "SCHEDULED") syncExpectedUrls();

const date = decision.action === "MINT_STUB" ? nextThu : decision.date;
fs.writeFileSync(process.env.WORK, [decision.action, decision.id, date, decision.file].join(" ") + "\n");
'

ACTION="$(awk '{print $1}' "$WORK")"
TARGET_ID="$(awk '{print $2}' "$WORK")"
TARGET_DATE="$(awk '{print $3}' "$WORK")"
TARGET_FILE="$(awk '{print $4}' "$WORK")"

echo "Action: $ACTION | $TARGET_ID | $TARGET_DATE | $TARGET_FILE"
while IFS= read -r line || [ -n "$line" ]; do
  [ -n "$line" ] && echo "$line"
done < "$PREVIEWFILE"

# ---------------------------------------------------------------------------
# Step 2: mint the next slot.
#
# The stub body is deliberately NOT committed: a committed placeholder would
# publish a live "TBD" page. The agent writes the real body during the
# following week and commits it then.
# ---------------------------------------------------------------------------
mint_next_slot() {
  node -e '
const fs = require("fs");
const path = require("path");
const proj = process.env.PROJ;
const today = process.env.TODAY;
const nextThu = process.env.NEXT_THU;
const schedPath = path.join(proj, "strategy", "PUBLISH-SCHEDULE.json");
const sched = JSON.parse(fs.readFileSync(schedPath, "utf8"));

// A future slot already exists - nothing to mint.
if (sched.posts.some(function (p) { return p.approved && p.publishDate > today; })) {
  process.exit(0);
}

const n = Math.max.apply(null, sched.posts.map(function (p) { return p.number; })) + 1;
const slug = "tbd-essay-" + n;
const stub = {
  id: "post-" + n,
  number: n,
  title: "TBD — Essay #" + n,
  file: "tbd-essay-" + n + ".md",
  publishDate: nextThu,
  approved: true,
  tags: ["post"],
};
sched.posts.push(stub);
fs.writeFileSync(schedPath, JSON.stringify(sched, null, 2) + "\n");

const body =
  "---\n" +
  "title: \"TBD — Essay #" + n + "\"\n" +
  "slug: \"" + slug + "\"\n" +
  "date: " + nextThu + "\n" +
  "tags:\n" +
  "  - post\n" +
  "author: Hugh Mc Gauran\n" +
  "excerpt: \"Stub — body to be written before " + nextThu + ".\"\n" +
  "layout: layouts/post.njk\n" +
  "permalink: /essays/" + slug + "/\n" +
  "---\n\n" +
  "*Placeholder. Body to be written before " + nextThu + ". *\n";
fs.writeFileSync(path.join(proj, "content", "posts", stub.file), body);
fs.writeFileSync(process.env.NEXTFILE, ["NEXT_STUB", stub.id, stub.publishDate, stub.file].join(" "));
'
}

# ---------------------------------------------------------------------------
# Step 3: build, commit, push.
# ---------------------------------------------------------------------------
build_and_gate() {
  echo "Running pre-deploy.sh"
  if ! bash scripts/pre-deploy.sh 2>&1 | tail -20; then
    echo "FAIL: pre-deploy failed — NOT committing."
    exit 4
  fi
}

push() {
  git push origin main 2>&1 | tail -3
}

# Commit the schedule entry for a slot so it survives a clean checkout. The
# placeholder body stays uncommitted.
commit_slot() {
  git add strategy/PUBLISH-SCHEDULE.json
  if ! git diff --cached --quiet; then
    git commit -m "$1" >/dev/null
    push
  fi
}

# Stage the schedule, the URL list, and every post whose body is real. A
# freshly minted placeholder stub must never be staged, or it would publish as
# a live "TBD" page. A real body for a future slot IS staged: that is the
# preview commit, and it must not be lost.
stage_target() {
  git add strategy/PUBLISH-SCHEDULE.json scripts/pre-deploy.sh || true
  while IFS= read -r f || [ -n "$f" ]; do
    [ -n "$f" ] && git add "content/posts/$f" || true
  done < "$REALFILE"
}

case "$ACTION" in
  MINT_STUB)
    mint_next_slot
    commit_slot "schedule: queue post for $NEXT_THU"
    echo "Minted stub post for $NEXT_THU — body needs to be written by then."
    exit 0
    ;;

  SCHEDULED)
    # A real body for a future date. Commit it as a preview so it is on disk,
    # built and reviewable, but leave the date alone: it publishes on its own
    # date, and bumping it here would publish a week early.
    build_and_gate
    stage_target
    if git diff --cached --quiet; then
      echo "SCHEDULED: $TARGET_ID ($TARGET_FILE) is queued for $TARGET_DATE — already committed as a preview."
    else
      git commit -m "preview: $TARGET_ID body for $TARGET_DATE" >/dev/null
      push
      echo "SCHEDULED: $TARGET_ID ($TARGET_FILE) is queued for $TARGET_DATE — committed as a preview, not published early."
    fi
    exit 0
    ;;

  STUB_PENDING)
    echo "STUB_PENDING: $TARGET_ID ($TARGET_FILE) still has placeholder body."
    echo "Schedule left untouched. ACTION REQUIRED: write the body before $TARGET_DATE."
    exit 0
    ;;

  BUMPED)
    ;;

  *)
    echo "Nothing to publish."
    exit 0
    ;;
esac

if [ -z "$TARGET_FILE" ]; then
  echo "Nothing to publish."
  exit 0
fi

POST_PATH="$PROJ/content/posts/$TARGET_FILE"
if [ ! -f "$POST_PATH" ]; then
  echo "FAIL: post file missing: $POST_PATH"
  exit 3
fi

python3 <<PY
import re
path = '$POST_PATH'
today = '$TODAY'
src = open(path).read()
src2 = re.sub(r'^date:\s*\d{4}-\d{2}-\d{2}', 'date: ' + today, src, count=1, flags=re.MULTILINE)
if not re.search(r'^\s*-\s*post\s*$', src2, flags=re.MULTILINE):
    src2 = re.sub(r'^(tags:\s*\n((?:\s*-\s*.+\n)+))', r'\1  - post\n', src2, count=1, flags=re.MULTILINE)
open(path, 'w').write(src2)
PY

build_and_gate
stage_target

if git diff --cached --quiet; then
  # The publish-day bump is a no-op when the schedule and the post's frontmatter
  # already carry today's date — which is what happens when the body landed on
  # an earlier preview-week commit. The deploy still has to run so the build's
  # date gate promotes the post on the homepage, so push an empty commit to
  # trigger it rather than skipping the push.
  git commit --allow-empty -m "weekly publish: publish $TARGET_ID to $TODAY" >/dev/null
else
  git commit -m "weekly publish: bump $TARGET_ID to $TODAY" >/dev/null
fi
push

# Keep the queue alive: publishing consumes it, so mint the next slot now.
mint_next_slot
NEXT_LINE="$(cat "$NEXTFILE" 2>/dev/null || true)"
[ -n "$NEXT_LINE" ] && commit_slot "schedule: queue the next post slot"

# ---------------------------------------------------------------------------
# Step 4: best-effort live URL verification (max 90s)
# ---------------------------------------------------------------------------
# Derive the URL from the post's own permalink. The filename (tbd-essay-N.md)
# is a placeholder — the published slug lives in the frontmatter, so a
# filename-derived URL 404s even after a successful deploy.
PERMALINK="$(grep -m1 '^permalink:' "$POST_PATH" | sed 's/^permalink:[[:space:]]*//' | tr -d '"\r' || true)"
LIVE_URL="https://purpleteam.ai${PERMALINK:-/essays/$(basename "$TARGET_FILE" .md)/}"
echo "Pushed. Verifying $LIVE_URL (up to 90s)..."
for i in 1 2 3 4 5 6; do
  HTTP=$(curl -sS --max-time 20 -o /dev/null -w '%{http_code}' "$LIVE_URL" 2>/dev/null || echo "000")
  if [ "$HTTP" = "200" ]; then
    echo "Live URL OK: $LIVE_URL"
    if [ -n "$NEXT_LINE" ]; then
      echo "$NEXT_LINE"
      echo "Next slot queued for $NEXT_THU. Its body still needs writing before then."
    fi
    exit 0
  fi
  sleep 15
done
echo "WARN: live URL still $HTTP after 90s."
echo "Manual: Netlify dashboard -> Trigger deploy -> Clear cache and deploy"
[ -n "$NEXT_LINE" ] && echo "$NEXT_LINE"
exit 0
