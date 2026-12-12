#!/bin/bash
# Puts the Linux package made by scripts/package-linux.sh online — what
# curl -fsSL https://aki-updates.vercel.app/linux | sh installs. Run only after Murilo's OK.
#   scripts/publish-linux.sh 0.14.3-beta.1-94b9cbe
# 1. the package on the linux-builds GitHub Release (the record, and where deploy-host.sh
#    fetches it back from on a computer that doesn't have it);
# 2. updates/linux.txt ("<id> <sha256>") committed and pushed;
# 3. aki-updates.vercel.app again (deploy-host.sh).
set -euo pipefail
cd "$(dirname "$0")/.."
id=${1:?usage: scripts/publish-linux.sh <id>}
name=Aki-$id-linux-x86_64.tar.gz
file=dist/linux/$id/$name
[ -f "$file" ] || { echo "run scripts/package-linux.sh first ($file is missing)" >&2; exit 1; }
sha=$(cut -d' ' -f1 "$file.sha256")

gh release view linux-builds --repo muriloprataviera/aki >/dev/null 2>&1 \
  || gh release create linux-builds --repo muriloprataviera/aki --prerelease --target main \
       --title "Aki for Linux (packages)" --notes "The packages curl -fsSL https://aki-updates.vercel.app/linux | sh installs. The newest is in updates/linux.txt."
gh release upload linux-builds "$file" --repo muriloprataviera/aki --clobber

echo "$id $sha" > updates/linux.txt
git add updates/linux.txt
# Only that file goes in the commit (anything else staged stays out). Already committed by
# an earlier try that stopped before the push or the deploy: go on.
git diff --cached --quiet HEAD -- updates/linux.txt || git commit -q -m "linux: package $id" -- updates/linux.txt
git push origin HEAD

scripts/deploy-host.sh
curl -fsS https://aki-updates.vercel.app/linux.txt | grep -q "$id" \
  && echo "Aki $id for Linux is out: curl -fsSL https://aki-updates.vercel.app/linux | sh" \
  || echo "warning: aki-updates doesn't show $id yet" >&2
