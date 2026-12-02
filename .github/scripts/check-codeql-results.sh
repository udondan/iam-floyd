#!/usr/bin/env bash
# Fails when a CodeQL analysis found an alert that has to block the merge: an
# alert of severity "error", or a security alert of severity high or critical
# (security-severity 7.0 or more). The analysis job itself succeeds whatever it
# finds, so the required job only sees findings through this check.
#
# Usage: check-codeql-results.sh <directory with the SARIF files of the analysis>
set -euo pipefail

dir="${1:?usage: check-codeql-results.sh <sarif-directory>}"

shopt -s nullglob
files=("$dir"/*.sarif)
if [[ ${#files[@]} -eq 0 ]]; then
  echo "No SARIF file in $dir" >&2
  exit 1
fi

# A result has its own level or takes the default level of its rule. The rules
# are in the driver and in the extensions (query packs) of each run.
blocking=$(jq -r '
  .runs[]
  | ([.tool.driver.rules[]?, .tool.extensions[]?.rules[]?]
     | map({key: .id, value: .}) | from_entries) as $rules
  | .results[]?
  | ($rules[.ruleId] // {}) as $rule
  | (.level // $rule.defaultConfiguration.level // "warning") as $level
  | (($rule.properties["security-severity"] // "0") | tonumber) as $severity
  | select($level == "error" or $severity >= 7.0)
  | .locations[0].physicalLocation as $loc
  | "\($loc.artifactLocation.uri // "?"):\($loc.region.startLine // "?"): \(.ruleId) (\($level), security severity \($severity)): \(.message.text)"
' "${files[@]}")

if [[ -n "$blocking" ]]; then
  echo "CodeQL found alerts that block the merge:"
  echo "$blocking"
  exit 1
fi
echo "CodeQL found no alert that blocks the merge."
