#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
output_dir=${VELA_CHECK_DIR:-Build}
mkdir -p "$output_dir"
xcrun swiftc -swift-version 5 Mac/ActionPlan.swift Mac/ActionScreen.swift Shared/SpokenCommand.swift Shared/VoiceTurn.swift Tests/Checks.swift -o "$output_dir/checks"
"$output_dir/checks"
