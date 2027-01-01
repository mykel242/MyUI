#!/usr/bin/env bash
# MyUI :: tools/release.sh
# Builds MyUI and MyUI_Test as zips and publishes them as a Forgejo release,
# for InterWoven to install (interwoven docs/handoff-addon-releases.md).
#
#   tools/release.sh                build, then create the release and upload
#   tools/release.sh --dry-run      build into dist/ only; nothing leaves the Mac
#   tools/release.sh --pr N         a PR build of this commit for pull request N
#                                   (CI; the title comes from $PR_TITLE)
#   tools/release.sh --pr-close N   delete pull request N's builds
#
# On a tag vX.Y.Z: a release, version X.Y.Z. Anywhere else: a beta, a
# prerelease named by `git describe --tags --long` (never tagged by hand);
# the newest PRERELEASES_KEPT betas are kept, releases never deleted.
#
# PR builds (2026-11-28, Mykel: "PR builds are for me --> forgejo"): a
# prerelease tagged pr<N>-<shortsha>, named "PR #N: <title>", zips versioned
# <describe>-pr<N>. One per pull request: a new push replaces the last, and
# closing or merging it deletes them. InterWoven's myui-pr track installs
# them; its beta tracks skip tags starting "pr". Never published to GitHub.
#
# Needs git, curl, zip and python3 (the CI image has no jq).
#
# The write token comes from $FORGEJO_TOKEN (CI: the RELEASE_TOKEN secret) or
# the file $FORGEJO_TOKEN_FILE
# (default ~/.config/forgejo/release-token). It is never printed, and never put on a
# command line: curl reads the header from a private temp file.

set -euo pipefail

HOST="https://git.jurassicfrog.com"
REPO="mykel/MyUI"
ADDONS=(MyUI MyUI_Test)
PRERELEASES_KEPT=10

DRY=0 PR="" CLOSE=""
usage() { echo "usage: tools/release.sh [--dry-run] [--pr N | --pr-close N]" >&2; exit 2; }
while [ $# -gt 0 ]; do
    case "$1" in
        --dry-run) DRY=1 ;;
        --pr) PR="${2:-}"; shift ;;
        --pr-close) CLOSE="${2:-}"; shift ;;
        *) usage ;;
    esac
    shift
done
for n in "$PR" "$CLOSE"; do [ -z "$n" ] || [[ "$n" =~ ^[0-9]+$ ]] || usage; done

ROOT="$(git rev-parse --show-toplevel)"
cd "$ROOT"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
API="$HOST/api/v1/repos/$REPO"
json() { python3 -c "import json,sys; d=json.load(sys.stdin); $1"; }

# The write token, into a header file curl reads (never on a command line).
auth() {
    local token="${FORGEJO_TOKEN:-}" f
    if [ -z "$token" ]; then
        f="${FORGEJO_TOKEN_FILE:-$HOME/.config/forgejo/release-token}"
        [ -r "$f" ] || { echo "release: no token (set FORGEJO_TOKEN or put it in $f)" >&2; exit 1; }
        token="$(tr -d '[:space:]' < "$f")"
    fi
    HDR="$STAGE/auth"
    ( umask 077; printf 'Authorization: token %s\n' "$token" > "$HDR" )
}

# Delete releases, and the tags they made, by "id tag" lines.
delete_releases() {
    while read -r id tag; do
        [ -n "$id" ] || continue
        curl -sS --fail-with-body -X DELETE -H @"$HDR" "$API/releases/$id" > /dev/null
        curl -sS -X DELETE -H @"$HDR" "$API/tags/$tag" > /dev/null || true
        echo "pruned   $tag"
    done
}

# A pull request's builds: "id tag" for each, all but $2 if given.
pr_builds() {
    curl -sS --fail-with-body -H @"$HDR" "$API/releases?limit=50" | PRN="$1" KEEP="${2:-}" json "
import os
for r in d:
    if r['tag_name'].startswith('pr' + os.environ['PRN'] + '-') and r['tag_name'] != os.environ['KEEP']:
        print(r['id'], r['tag_name'])"
}

if [ -n "$CLOSE" ]; then
    auth
    pr_builds "$CLOSE" | delete_releases
    echo "closed   PR #$CLOSE: its builds are gone"
    exit 0
fi

# 1. Every build names a commit.
if [ -n "$(git status --porcelain)" ]; then
    echo "release: the tree has uncommitted changes; commit or stash first" >&2
    exit 1
fi
SHA="$(git rev-parse HEAD)"

# 2. The version, from git.
# A prerelease's tag (vX.Y.Z-N-gSHA) is never a base for the next one's name.
# Nor is a PR build's (pr<N>-<sha>): PR #15, fast-forwarded with its build still
# there, made a "beta" called pr15-e609cb2-0-ge609cb2 that no track offers.
EXACT="$(git tag --points-at HEAD | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -1 || true)"
if [ -n "$PR" ]; then
    base="$(git describe --tags --long --match 'v[0-9]*' --exclude 'v*-[0-9]*-g[0-9a-f]*')"
    TAG="pr$PR-${SHA:0:7}"; PRERELEASE=true; VERSION="${base#v}-pr$PR"
    NAME="PR #$PR: ${PR_TITLE:-pull request $PR}"
elif [ -n "$EXACT" ]; then
    TAG="$EXACT"; PRERELEASE=false; VERSION="${TAG#v}"; NAME="$VERSION"
else
    TAG="$(git describe --tags --long --match 'v[0-9]*' --exclude 'v*-[0-9]*-g[0-9a-f]*')"; PRERELEASE=true
    VERSION="${TAG#v}"; NAME="$VERSION"
fi

# 3. The zips: each addon folder at the top, its .toc stamped.
DIST="$ROOT/dist"
mkdir -p "$DIST"
ZIPS=()
for addon in "${ADDONS[@]}"; do
    dir="$STAGE/$addon"
    mkdir -p "$dir"
    # export-ignore in .gitattributes is honoured by git archive.
    git archive --format=tar HEAD "$addon" | tar -x -C "$dir"
    toc="$dir/$addon/$addon.toc"
    [ -f "$toc" ] || { echo "release: $addon has no $addon.toc" >&2; exit 1; }
    sed -i.bak -E "s/^## Version:.*/## Version: $VERSION/" "$toc" && rm -f "$toc.bak"
    zip="$DIST/$addon-$VERSION.zip"
    rm -f "$zip"
    (cd "$dir" && zip -qrX "$zip" "$addon")
    ZIPS+=("$zip")
done

echo "version  $VERSION ($([ -n "$PR" ] && echo "PR #$PR build" || { [ "$PRERELEASE" = true ] && echo prerelease || echo release; }))"
echo "commit   $SHA"
for z in "${ZIPS[@]}"; do echo "built    ${z#$ROOT/}"; done

if [ "$DRY" = 1 ]; then
    echo "dry run: nothing uploaded"
    exit 0
fi

# 4. The release, and its zips.
auth

# The tag goes up with git itself. Over HTTPS with the token in CI (passed
# through git's environment config, never on a command line); by hand, to
# origin with the usual credentials.
push_tag() {
    if [ -n "${FORGEJO_TOKEN:-}" ]; then
        GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=http.extraHeader \
            GIT_CONFIG_VALUE_0="Authorization: token $FORGEJO_TOKEN" \
            git push -q "$HOST/$REPO.git" "refs/tags/$1"
    else
        git push -q origin "refs/tags/$1"
    fi
}

# Already made (a rerun, or a run that stopped part way): finish it --
# upload whichever zips it lacks -- rather than make it again.
ID=""
existing="$(curl -sS -H @"$HDR" "$API/releases/tags/$TAG")"
ID="$(json 'print(d.get("id") or "")' <<<"$existing" 2>/dev/null || true)"

body="$(TAG="$TAG" SHA="$SHA" NAME="$NAME" PRE="$PRERELEASE" PRN="$PR" URL="$HOST/$REPO" python3 -c '
import json, os
b = {"tag_name": os.environ["TAG"], "target_commitish": os.environ["SHA"],
     "name": os.environ["NAME"], "prerelease": os.environ["PRE"] == "true"}
if os.environ["PRN"]:
    b["body"] = "A build of pull request #%s, for testing: %s/pulls/%s. Replaced by its next push; deleted when it is merged or closed." % (os.environ["PRN"], os.environ["URL"], os.environ["PRN"])
print(json.dumps(b))')"
# The tag first. Forgejo 7.0 makes a release on a tag that does not exist
# yet without making the tag, and dates that release 1970-01-01: it then
# sorts below every other release (InterWoven never sees it as newest, and
# pruning by created_at deletes the wrong ones).
code="$(curl -sS -o /dev/null -w '%{http_code}' -H @"$HDR" "$API/tags/$TAG")"
if [ -z "$ID" ] && [ "$code" != 200 ]; then
    # Not POST /tags: on 2026-11-27 that left a release row with no git tag
    # behind it, and the name could not be used again.
    git tag -f "$TAG" "$SHA" > /dev/null
    push_tag "$TAG" || { echo "release: tag $TAG not pushed" >&2; exit 1; }
    echo "tagged   $TAG at ${SHA:0:7}"
fi

if [ -n "$ID" ]; then
    echo "release  $TAG exists already (id $ID); checking its zips"
else
    resp="$(curl -sS --fail-with-body -X POST -H @"$HDR" -H "Content-Type: application/json" \
        "$API/releases" -d "$body")" || { echo "release: create failed: $resp" >&2; exit 1; }
    ID="$(json 'print(d["id"])' <<<"$resp")"
    echo "release  $HOST/$REPO/releases/tag/$TAG (id $ID)"
fi

# Confirm what Forgejo made: the tag is there, on this commit, and the
# release has a real date.
# A tag just pushed may reach the API a moment later, so it is asked for a
# few times.
tagjson=""
for wait in 0 2 3 5 10; do
    sleep "$wait"
    tagjson="$(curl -sS --fail-with-body -H @"$HDR" "$API/tags/$TAG")" && break
    tagjson=""
done
[ -n "$tagjson" ] || { echo "release: FAILED -- release $ID has no tag $TAG" >&2; exit 1; }
got="$(json 'print(d["commit"]["sha"])' <<<"$tagjson")"
[ "$got" = "$SHA" ] || { echo "release: FAILED -- tag $TAG is on $got, not $SHA" >&2; exit 1; }
# Forgejo files a pushed tag in the background; a release made before that
# lands reads 1970-01-01 until it does (run 14, 2026-11-28: dated 1970 in
# CI, 18:39 when read by hand minutes later). So the date is asked for a few
# times, and only a date that never settles fails the run.
made=""
for wait in 0 2 3 5 10 20 30; do
    sleep "$wait"
    rel="$(curl -sS --fail-with-body -H @"$HDR" "$API/releases/$ID")" \
        || { echo "release: FAILED -- could not read release $ID: $rel" >&2; exit 1; }
    made="$(json 'print(d["created_at"])' <<<"$rel")"
    case "$made" in 1970*|"") ;; *) break ;; esac
done
have="$(json 'print(" ".join(a["name"] for a in d.get("assets") or []))' <<<"$rel")"
case "$made" in
    1970*|"") echo "release: FAILED -- release $ID is still dated '$made' after a minute" >&2; exit 1 ;;
esac
echo "dated    $made"

for z in "${ZIPS[@]}"; do
    name="$(basename "$z")"
    case " $have " in *" $name "*) echo "has      $name"; continue ;; esac
    up="$(curl -sS --fail-with-body -X POST -H @"$HDR" \
        -F "attachment=@$z" "$API/releases/$ID/assets?name=$name")" \
        || { echo "release: upload of $name failed: $up" >&2; exit 1; }
    echo "uploaded $name"
done

# 5. A PR keeps only this build. Betas: the newest PRERELEASES_KEPT (PR
# builds are not counted); the older ones go, with the tags they made.
if [ -n "$PR" ]; then
    pr_builds "$PR" "$TAG" | delete_releases
elif [ "$PRERELEASE" = true ]; then
    curl -sS --fail-with-body -H @"$HDR" "$API/releases?limit=50" | json "
import re
beta = re.compile(r'^v\\d+\\.\\d+\\.\\d+-\\d+-g[0-9a-f]+$')
pre = sorted((r for r in d if r['prerelease'] and beta.match(r['tag_name'])),
             key=lambda r: r['created_at'], reverse=True)
for r in pre[$PRERELEASES_KEPT:]: print(r['id'], r['tag_name'])" | delete_releases
fi
