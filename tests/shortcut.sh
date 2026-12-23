#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
name="Test $(uuidgen)"
file=".build/$name.unsigned.shortcut"
trap 'rm -f "$file"' EXIT
scripts/shortcut.sh --local taplaunch-test "$name"
get() { plutil -extract "$1" raw "$file"; }
first=WFWorkflowActions.0.WFWorkflowActionParameters
save=WFWorkflowActions.1.WFWorkflowActionParameters
test "$(get WFWorkflowName)" = "$name"
test "$(get "$save.WFFileDestinationPath")" = TapLaunch/taplaunch-test.txt
test "$(get "$save.WFSaveFileOverwrite")" = true
test "$(get "$save.WFAskWhereToSave")" = false
test "$(get "$save.WFInput.Value.OutputUUID")" = "$(get "$first.UUID")"
echo '快捷指令模板检查通过'
