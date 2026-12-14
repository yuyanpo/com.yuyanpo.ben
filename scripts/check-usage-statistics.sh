#!/bin/zsh
set -euo pipefail
repo_dir="${0:A:h:h}"
output="$repo_dir/build/usage-validation"
mkdir -p "$output"
swiftc -swift-version 6 -parse-as-library \
  "$repo_dir"/Ben/Models/*.swift \
  "$repo_dir"/Ben/Services/{TranslationProvider,BaiduTranslationProvider,BaiduRequestToken,TextSpeechController}.swift \
  "$repo_dir/Tests/UsageStatisticsChecks.swift" \
  -o "$output/check-usage-statistics"
"$output/check-usage-statistics"
