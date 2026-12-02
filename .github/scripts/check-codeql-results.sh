#!/usr/bin/env bash
# Fails when a CodeQL analysis found an alert that has to block the merge: an
# alert of severity "error", or a security alert of severity high or critical
# (security-severity 7.0 or more). The analysis job itself succeeds whatever it
# finds, so the required job only sees findings through this check.
#
# With the ID of the uploaded results (SARIF_ID), it checks the open code
# scanning alerts of the analysis on GitHub, so an alert dismissed there (for
# example as "used in tests") no longer blocks. It only trusts the alerts once
# GitHub has finished processing that upload, since the analyze step goes on
# when processing takes too long. Without an upload, when the processing does
# not complete, or when the alerts can't be read, it checks the SARIF files of
# the analysis, where no alert is dismissed.
#
# Usage: check-codeql-results.sh <directory with the SARIF files> <category>
# Environment: SARIF_ID, GH_TOKEN, GITHUB_REPOSITORY, GITHUB_REF.
set -euo pipefail

dir="${1:?usage: check-codeql-results.sh <sarif-directory> <category>}"
category="${2:?usage: check-codeql-results.sh <sarif-directory> <category>}"

# Waits until GitHub has processed the upload SARIF_ID; fails when the
# processing fails or does not complete within five minutes.
upload_processed() {
  local status
  for _ in $(seq 30); do
    status=$(gh api "repos/$GITHUB_REPOSITORY/code-scanning/sarifs/$SARIF_ID" --jq .processing_status) || return 1
    case "$status" in
      complete) return 0 ;;
      failed) return 1 ;;
    esac
    sleep 10
  done
  return 1
}

# Prints the blocking open alerts of the category on the ref; fails when the
# alerts can't be read.
blocking_alerts() {
  local alerts
  # The parameters go through -f, so gh encodes a ref like refs/heads/a&b.
  alerts=$(gh api --paginate --method GET "repos/$GITHUB_REPOSITORY/code-scanning/alerts" \
    -f ref="$GITHUB_REF" -f state=open -f tool_name=CodeQL -F per_page=100) || return 1
  jq -rs --arg category "$category" '
    add // []
    | .[]
    | select(.most_recent_instance.category == $category)
    | select(.rule.severity == "error"
        or (.rule.security_severity_level | IN("high", "critical")))
    | .most_recent_instance as $instance
    | "\($instance.location.path):\($instance.location.start_line): \(.rule.id) (\(.rule.severity), security severity \(.rule.security_severity_level // "none")): \($instance.message.text) \(.html_url)"
  ' <<< "$alerts"
}

# Prints the blocking results of the SARIF files.
blocking_results() {
  shopt -s nullglob
  local files=("$dir"/*.sarif)
  if [[ ${#files[@]} -eq 0 ]]; then
    echo "No SARIF file in $dir" >&2
    return 1
  fi
  # A result has its own level or takes the default level of its rule. The
  # rules are in the driver and in the extensions (query packs) of each run.
  jq -r '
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
  ' "${files[@]}"
}

if [[ -n "${SARIF_ID:-}" ]] && upload_processed && blocking=$(blocking_alerts); then
  source="open alerts on GitHub"
else
  echo "Checking the SARIF files: the alerts of this analysis on GitHub can't be read."
  blocking=$(blocking_results)
  source="results of the analysis"
fi

if [[ -n "$blocking" ]]; then
  echo "CodeQL found alerts that block the merge ($source):"
  echo "$blocking"
  echo "Fix them, or dismiss a false positive on GitHub with its reason."
  exit 1
fi
echo "CodeQL found no alert that blocks the merge ($source)."
