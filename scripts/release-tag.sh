#!/bin/sh
# Signs and pushes the release tag vX.Y from MacBot, the Mac mini (D25, docs/DEVELOPMENT.md "Releases"): run once the
# user has merged rc (or a hotfix/… branch) into main on GitHub. The release workflow takes it from there: the GitHub
# release, then the App Store build, submitted for review.
#   scripts/release-tag.sh [--dry-run]
# --dry-run: every check, and a signature on a scratch file, but no tag.
#
# It refuses unless main is checked out, clean and at origin/main; its newest commit is a merged pull request from rc
# or hotfix/…; MARKETING_VERSION is one value, above the last release, with no tag yet; CHANGELOG.md has its
# "## [X.Y] - YYYY-MM-DD" section; and FERRY_PRERELEASE is empty. The key is MacBot's own (~/.ssh/ferry_release_macbot,
# trusted as "ferry-release-macbot" in RELEASE_SIGNERS); its passphrase is the login Keychain's "ferry-release-signing"
# item. The key is in the SSH agent only while this runs.
set -eu
cd "$(dirname "$0")/.."

dry=0
case "${1-}" in
  --dry-run) dry=1 ;;
  '') ;;
  *) echo "usage: scripts/release-tag.sh [--dry-run]" >&2; exit 2 ;;
esac
key=$HOME/.ssh/ferry_release_macbot
item=ferry-release-signing
fail() { echo "release-tag: $*" >&2; exit 1; }

[ -f "$key" ] && [ -f "$key.pub" ] || fail "no signing key at $key (docs/DEVELOPMENT.md, Releases)"
/usr/bin/security find-generic-password -s "$item" >/dev/null 2>&1 || fail "no '$item' item in the login Keychain (the key's passphrase)"

git fetch -q origin main --tags
[ "$(git rev-parse --abbrev-ref HEAD)" = main ] || fail "check out main first: git switch main && git pull --ff-only"
[ -z "$(git status --porcelain --untracked-files=no)" ] || fail "the checkout has changes"
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || fail "main isn't at origin/main: git pull --ff-only"

# The release is the user's merge on GitHub: never tag anything else.
[ "$(git rev-list --parents -n1 HEAD | wc -w)" -eq 3 ] || fail "main's newest commit isn't a merge"
subject=$(git log -1 --format=%s)
printf '%s\n' "$subject" | grep -qE '^Merge pull request #[0-9]+ from [^ /]+/(rc|hotfix/[^ ]+)$' ||
  fail "main's newest commit isn't a merged pull request from rc or hotfix/…: $subject"

version=$(sed -n 's/^[[:space:]]*MARKETING_VERSION = \([0-9.]*\);$/\1/p' Ferry.xcodeproj/project.pbxproj | sort -u)
[ -n "$version" ] && [ "$(printf '%s\n' "$version" | wc -l)" -eq 1 ] || fail "MARKETING_VERSION isn't one value: $version"
tag=v$version
git rev-parse -q --verify "refs/tags/$tag" >/dev/null && fail "$tag exists already"
last=$(git tag -l 'v*' | grep -v -- - | sed 's/^v//' | sort -V | tail -1)
[ "$version" != "$last" ] && [ "$(printf '%s\n%s\n' "$last" "$version" | sort -V | tail -1)" = "$version" ] ||
  fail "$version isn't above the last release, $last"
grep -qE "^## \[$version\] - [0-9]{4}-[0-9]{2}-[0-9]{2}$" CHANGELOG.md || fail "CHANGELOG.md has no '## [$version] - YYYY-MM-DD'"
label=$(sed -n 's/^FERRY_PRERELEASE *= *//p' Config/Base.xcconfig)
[ -z "$label" ] || fail "FERRY_PRERELEASE is '$label': a release candidate is never released"

# The key, from the Keychain's passphrase, for as long as this runs.
ask=$(mktemp "${TMPDIR:-/tmp}/askpass.XXXXXX")
scratch=$(mktemp -d "${TMPDIR:-/tmp}/release-tag.XXXXXX")
trap 'rm -rf "$ask" "$scratch"; ssh-add -d "$key.pub" >/dev/null 2>&1 || true' EXIT
printf '#!/bin/sh\nexec /usr/bin/security find-generic-password -s %s -w\n' "$item" >"$ask"
chmod 700 "$ask"
SSH_ASKPASS="$ask" SSH_ASKPASS_REQUIRE=force DISPLAY=:0 ssh-add "$key" </dev/null >/dev/null 2>&1 ||
  fail "couldn't load the key (is the login Keychain unlocked?)"
printf 'ferry-release-macbot namespaces="git" %s\n' "$(cut -d' ' -f1,2 "$key.pub")" >"$scratch/allowed_signers"

if [ "$dry" = 1 ]; then
  echo "probe" >"$scratch/probe"
  ssh-keygen -Y sign -n git -f "$key.pub" "$scratch/probe" >/dev/null 2>&1 || fail "the key doesn't sign"
  ssh-keygen -Y verify -n git -f "$scratch/allowed_signers" -I ferry-release-macbot -s "$scratch/probe.sig" \
    <"$scratch/probe" >/dev/null 2>&1 || fail "the scratch signature doesn't verify"
  echo "Dry run: would sign and push $tag on $(git rev-parse --short HEAD) ($subject); the key signs."
  exit 0
fi

git -c gpg.format=ssh -c user.signingkey="$key.pub" tag -s "$tag" -m "Ferry Messenger $tag"
git -c gpg.ssh.allowedSignersFile="$scratch/allowed_signers" tag -v "$tag" >/dev/null 2>&1 ||
  { git tag -d "$tag" >/dev/null; fail "$tag didn't verify, so it was deleted"; }
git push -q origin "$tag"
echo "Pushed $tag ($(git rev-parse --short HEAD)). The release workflow publishes it, then submits the App Store build:"
echo "https://github.com/luisten/ferry-messenger/actions/workflows/release.yml"
