#!/usr/bin/env bash
set -euo pipefail
: "${CURSEFORGE_TOKEN:?Configure the CURSEFORGE_TOKEN Actions secret}"
: "${CURSEFORGE_PROJECT_ID:?Configure the CURSEFORGE_PROJECT_ID Actions variable}"
: "${CHANGELOG:?Enter Markdown release notes for CurseForge}"
[[ "$CURSEFORGE_PROJECT_ID" =~ ^[1-9][0-9]*$ ]]
[[ $# == 1 && -f "$1" ]]
archive=$1
toc=$(unzip -p "$archive" AnglerForth/AnglerForth.toc | tr -d '\r')
interface=$(sed -n 's/^## Interface: //p' <<< "$toc")
version=$(sed -n 's/^## Version: //p' <<< "$toc")
[[ "$interface" == 16001 && "$version" =~ ^([0-9]+\.[0-9]+\.[0-9]+(-(alpha|beta)(\.[0-9]+)?)?|[0-9]+\.[0-9]+b[1-9][0-9]*)$ ]]
api=https://wow.curseforge.com/api
header="X-Api-Token: $CURSEFORGE_TOKEN"
versions=$(curl --fail-with-body --silent --show-error --header "$header" "$api/game/versions")
version_id=$(jq -er '[.[] | select(.name == "1.60.1")] | if length == 1 and (.[0].id | type) == "number" then .[0].id else error("Expected one CurseForge Forever 1.60.1 game version") end' <<< "$versions")
release_type=release
if [[ "$version" == *alpha* ]]; then release_type=alpha
elif [[ "$version" == *beta* || "$version" == *b* ]]; then release_type=beta; fi
metadata=$(jq -n --arg notes "$CHANGELOG" --arg version "$version" --arg release_type "$release_type" --argjson id "$version_id" '{changelog: $notes, changelogType: "markdown", releaseType: $release_type, displayName: ("AnglerForth " + $version + " (Forever)"), gameVersions: [$id]}')
response=$(curl --fail-with-body --silent --show-error --header "$header" --form-string "metadata=$metadata" --form "file=@$archive;type=application/zip" "$api/projects/$CURSEFORGE_PROJECT_ID/upload-file")
file_id=$(jq -er '.id | numbers | select(. > 0)' <<< "$response")
echo "Submitted AnglerForth $version to CurseForge (file ID $file_id)."
