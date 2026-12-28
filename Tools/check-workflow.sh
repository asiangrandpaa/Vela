#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p Build
compile_workflow_check() {
  xcrun swiftc -D WORKFLOW_CHECKS -swift-version 5 Shared/VoiceTurn.swift Shared/Voice.swift Shared/StreamingSpeech.swift \
    Shared/SpokenCommand.swift Shared/Session.swift Shared/Nearby.swift Shared/NearbySession.swift \
    Mac/ActionPlan.swift Mac/MacActions.swift Mac/ActionScreen.swift "$1" -o "$2"
}
echo "Running session and action checks..."
compile_workflow_check Tests/Workflow.swift Build/run-workflow
Build/run-workflow
if [ "${1:-}" = "--speech" ]; then
  echo "Preparing four synthesized recordings. Each will play through the recognizer in real time."
  compile_workflow_check Tests/StreamingCheck.swift Build/stream-check
  say -v Samantha -o Build/english.aiff 'Open Safari and then open a new tab. [[slnc 1800]] Show me the file menu. [[slnc 1800]] Click it. [[slnc 2000]]'
  say -v Samantha -o Build/workflow.aiff 'Note call Priya tomorrow. [[slnc 2200]] Clear the note. [[slnc 2200]] How do I open a new tab? [[slnc 2200]]'
  say -v Lekha -o Build/hindi.aiff 'सफारी खोलो। [[slnc 2100]] नीचे स्क्रॉल करो। [[slnc 2100]] फ़ाइल दिखाओ। [[slnc 2100]] रुक जाओ। [[slnc 2100]]'
  say -v Rishi -o Build/hinglish.aiff 'Safari kholo. [[slnc 2100]] Scroll down karo. [[slnc 2100]] File pe click karo. [[slnc 2100]] Naya tab kholo. [[slnc 2100]]'
  echo "Hindi and Hinglish are diagnostic samples. Check the matched counts."
  for fixture in english workflow hindi hinglish; do
    case "$fixture" in
      hindi|hinglish) locale=en-IN ;;
      *) locale=en-US ;;
    esac
    echo "Streaming $fixture through $locale..."
    python3 -c 'import subprocess,sys; subprocess.run(sys.argv[1:],check=True,timeout=60)' Build/stream-check "Build/$fixture.aiff" -voiceLocale "$locale" -continuous YES -reviewSpeech NO -voicePause 0.85
  done
fi
echo "All requested workflow checks finished."
exit 0
