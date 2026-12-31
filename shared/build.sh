#!/bin/bash
# Builds the code the three servers share and puts it into their libs folders. Commit it there afterwards.
#   shared/build.sh          build, test and hand out
#   shared/build.sh check    only tell whether every server has the current one
set -euo pipefail
cd "$(dirname "$0")"

if [ "${1:-}" = check ]; then bash gradlew --console=plain -q jar; else bash gradlew --console=plain -q clean test jar; fi
jar=$(ls build/libs/openbancho-shared-*.jar)

for server in bancho.jar lazer.jar koneko-web; do
	target=../$server/libs/$(basename "$jar")
	if [ "${1:-}" = check ]; then
		cmp -s "$jar" "$target" || { echo "$server has another version of the shared code: run shared/build.sh" >&2; exit 1; }
	else
		mkdir -p "../$server/libs"
		rm -f ../$server/libs/openbancho-shared-*.jar
		cp "$jar" "$target"
	fi
done
echo "All three servers have $(basename "$jar")"
