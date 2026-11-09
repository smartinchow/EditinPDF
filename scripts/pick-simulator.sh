#!/bin/bash
# Prints the UDID of the simulator the app's Xcode tests should run on: the first available iPhone on the
# newest iOS runtime that is installed. No device name is written down anywhere, because the set of
# devices differs between developer machines and CI runner images (an "iPhone 17 Pro" exists on iOS 26
# images and not on the iOS 27 one).
#
#   udid=$(scripts/pick-simulator.sh)
#   xcodebuild test ... -destination "platform=iOS Simulator,id=$udid"
#
# stdout is the UDID and nothing else; what was picked goes to stderr. Exits 1 when there is no iPhone
# simulator on any iOS runtime, after listing what there is.
#
# The UI tests open their documents from the document browser's "On My iPhone", which needs the Files app
# in the runtime. So a runtime is passed over, while any other runtime has an iPhone, when:
#   - it has no Files.app: the iOS 27.1 runtime (24A94425), whose only device is the iPhone Duo, has none,
#     and "On My iPhone" lists no app folders there;
#   - its version is in SKIPPED_RUNTIMES: iOS 27.2 (24B8117) has Files, but it cannot open an app's own
#     folder ("Cannot find source for location ... FILocalAppContainerNode" in the log), so the browser
#     shows that folder empty. iOS 27.0 opens it, and a plain folder opens on 27.2.
# When every runtime with an iPhone is passed over, the newest is used anyway, with a warning.
set -euo pipefail

SKIPPED_RUNTIMES="27.2"

# The identifiers of the iOS runtimes without a Files app, space-separated.
without_files=""
while IFS=$'\t' read -r identifier root; do
  [[ -d "$root/Applications/Files.app" ]] || without_files+="$identifier "
done < <(xcrun simctl list runtimes --json | jq -r '.runtimes[] | select(.platform == "iOS") | [.identifier, .runtimeRoot] | @tsv')

devices="$(xcrun simctl list devices available --json)"

# One entry per iOS runtime ("...SimRuntime.iOS-26-5" is iOS 26.5) that has at least one available iPhone,
# sorted so that runtimes not passed over come last and, within each group, newer versions come later
# (versions compare as number lists, so 26.10 is above 26.5); the first iPhone of the last entry in
# simctl's own order.
picked="$(jq -r --arg skipped "$SKIPPED_RUNTIMES" --arg nofiles "$without_files" '
  def runtime_version: capture("SimRuntime\\.iOS-(?<v>[0-9]+(-[0-9]+)*)$").v | split("-") | map(tonumber);
  ($skipped | split(" ") | map(select(. != ""))) as $skip
  | ($nofiles | split(" ") | map(select(. != ""))) as $nofiles
  | [ .devices | to_entries[]
    | select(.key | test("SimRuntime\\.iOS-[0-9]+(-[0-9]+)*$"))
    | { runtime: .key,
        version: (.key | runtime_version),
        iphones: [ .value[] | select(.isAvailable != false and (.name | startswith("iPhone"))) ] }
    | .label = (.version | map(tostring) | join("."))
    | .usable = ((.label | IN($skip[]) | not) and (.runtime | IN($nofiles[]) | not))
    | select(.iphones | length > 0) ]
  | sort_by(.usable, .version) | last
  | select(. != null)
  | [ .iphones[0].udid, .iphones[0].name, .label, (if .usable then "" else "skipped" end) ]
  | @tsv
' <<<"$devices")"

if [[ -z "$picked" ]]; then
  echo "pick-simulator: no available iPhone simulator on an iOS runtime. What is installed:" >&2
  xcrun simctl list devices available >&2 || true
  exit 1
fi

IFS=$'\t' read -r udid name version skipped <<<"$picked"
if [[ -n "$skipped" ]]; then
  echo "pick-simulator: every runtime with an iPhone is passed over; UI tests that open a document may fail on iOS $version" >&2
fi
echo "pick-simulator: $name, iOS $version ($udid)" >&2
echo "$udid"
