#!/bin/bash
# Builds and installs AppVolumes into /Applications, then launches it.
set -e
cd "$(dirname "$0")"
./build.sh
pkill -x AppVolumes 2>/dev/null || true; sleep 0.5
rm -rf /Applications/AppVolumes.app
cp -R build/AppVolumes.app /Applications/
open /Applications/AppVolumes.app
echo "Installed to /Applications/AppVolumes.app"
