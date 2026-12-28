#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p Build
xcrun swiftc -swift-version 5 Mac/ActionPlan.swift Mac/ActionScreen.swift Shared/NearbySession.swift Shared/SpokenCommand.swift Shared/VoiceTurn.swift iPhone/PhoneActionParser.swift Tests/Checks.swift -o Build/checks
Build/checks
