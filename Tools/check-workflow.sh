#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
output_dir=${VELA_CHECK_DIR:-Build}
mkdir -p "$output_dir"
compile_workflow_check() {
  xcrun swiftc -D WORKFLOW_CHECKS -swift-version 5 Shared/VoiceTurn.swift Shared/Voice.swift Shared/StreamingSpeech.swift \
    Shared/SpokenCommand.swift Shared/LocalPlanner.swift Shared/Session.swift \
    Mac/ActionPlan.swift Mac/MacActions.swift Mac/ActionScreen.swift "$1" -o "$2"
}
echo "Running session and action checks..."
compile_workflow_check Tests/Workflow.swift "$output_dir/run-workflow"
"$output_dir/run-workflow"
compile_workflow_check Tests/Offline.swift "$output_dir/offline"
"$output_dir/offline"
if [ "${1:-}" = "--local-model" ]; then
  "$output_dir/offline" --local-model
fi
if [ "${1:-}" = "--speech" ]; then
  echo "Preparing four synthesized recordings. Each will play through the recognizer in real time."
  compile_workflow_check Tests/StreamingCheck.swift "$output_dir/stream-check"
  say -v Samantha -o "$output_dir/english.aiff" 'Open Safari and then open a new tab. [[slnc 1800]] Show me the file menu. [[slnc 1800]] Click it. [[slnc 2000]]'
  say -v Samantha -o "$output_dir/workflow.aiff" 'Note call Priya tomorrow. [[slnc 2200]] Clear the note. [[slnc 2200]] How do I open a new tab? [[slnc 2200]]'
  say -v Lekha -o "$output_dir/hindi.aiff" 'सफारी खोलो। [[slnc 2100]] नीचे स्क्रॉल करो। [[slnc 2100]] फ़ाइल दिखाओ। [[slnc 2100]] रुक जाओ। [[slnc 2100]]'
  say -v Rishi -o "$output_dir/hinglish.aiff" 'Safari kholo. [[slnc 2100]] Scroll down karo. [[slnc 2100]] File pe click karo. [[slnc 2100]] Naya tab kholo. [[slnc 2100]]'
  echo "Hindi and Hinglish are diagnostic samples. Check the matched counts."
  for fixture in english workflow hindi hinglish; do
    case "$fixture" in
      hindi|hinglish) locale=en-IN ;;
      *) locale=en-US ;;
    esac
    echo "Streaming $fixture through $locale..."
    python3 -c 'import subprocess,sys; subprocess.run(sys.argv[1:],check=True,timeout=60)' "$output_dir/stream-check" "$output_dir/$fixture.aiff" -voiceLocale "$locale" -continuous YES -reviewSpeech NO -voicePause 0.85
  done
fi
echo "All requested workflow checks finished."
exit 0
