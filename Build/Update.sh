#!/usr/bin/env bash
# Takes LatestBuild.json from a published release, checks it and writes it into the branch main. The workflow "Update" runs this.
#
#   ./Build/Update.sh <tag>
set -euo pipefail

cd "$(dirname "$0")/.."
old=$(jq --raw-output .version LatestBuild.json)
new=$(mktemp)
gh release download "$1" --pattern LatestBuild.json --output "$new" --clobber || { echo "The release $1 has no LatestBuild.json, so it is no update."; exit 0; }
version=$(jq --raw-output --exit-status .version "$new")
if [ "$version" = "$old" ] || [ "$(printf '%s\n%s\n' "$old" "$version" | sort --version-sort | tail -1)" = "$old" ]; then
	echo "Version $old is on main already, $version is not newer."
	exit 0
fi

# Nobody may get an update whose files are missing.
jq --raw-output --exit-status '.packages[] | "\(.size) \(.url)"' "$new" | tr --delete '\r' | while read -r size url; do
	found=$(curl --fail --silent --show-error --location --head --retry 5 --retry-all-errors "$url" | tr --delete '\r' | awk 'tolower($1) == "content-length:" {length_ = $2} END {print length_}')
	if [ "$found" != "$size" ]; then
		echo "$url has $found bytes, but LatestBuild.json names $size." >&2
		exit 1
	fi
	echo "$url: $size bytes"
done

cp "$new" LatestBuild.json
git config user.name 'github-actions[bot]'
git config user.email '41898282+github-actions[bot]@users.noreply.github.com'
git commit --quiet --message "LatestBuild.json: version $version" LatestBuild.json
git push
echo "Installed programs offer version $version now."
