#!/bin/sh
# Runs this repo's CI checks on this Mac, the same steps as the GitHub
# workflow's job, in a clean clone of HEAD so uncommitted changes can't hide
# a failure. With --report, it also posts the result on the commit as a
# "macos (local)" status, so it shows next to GitHub's Linux check.
#
# GitHub runs Linux on every push and macOS only when asked (workflow
# dispatch), because hosted macOS runners are slow to get and often don't
# start at all; macOS is checked here for every change instead.
set -u
cd "$(dirname "$0")/.." || exit 2
report=0
[ "${1:-}" = "--report" ] && report=1
sha=$(git rev-parse HEAD)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
git clone -q --no-hardlinks . "$work/repo"
git -C "$work/repo" checkout -q "$sha"
start=$(date +%s)
if (cd "$work/repo" && make simplec && make test && sh tests/opt_noopt.sh) > "$work/log" 2>&1; then
    state=success
else
    state=failure
fi
secs=$(( $(date +%s) - start ))
tail -n 15 "$work/log"
echo "macos (local): $state for ${sha%"${sha#???????}"} in ${secs}s on $(sw_vers -productVersion 2>/dev/null) $(uname -m)"
if [ "$report" = 1 ]; then
    repo=$(git remote get-url origin | sed -E 's#^.*github\.com[:/]##; s#\.git$##')
    gh api "repos/$repo/statuses/$sha" -f state="$state" -f context="macos (local)" \
        -f description="make test on $(uname -m) macOS $(sw_vers -productVersion), ${secs}s" > /dev/null \
        && echo "reported on $repo@${sha%"${sha#???????}"}"
fi
[ "$state" = success ]
