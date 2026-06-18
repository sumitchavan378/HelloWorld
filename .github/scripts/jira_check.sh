#!/bin/bash

set -e

# Variables
JIRA_BASE_URL="https://alshayagroup.atlassian.net"
IMPACT_FIELD_ID="customfield_11322"

# Validate required inputs
if [[ -z "$GITHUB_TOKEN" ]]; then
  echo "ERROR: GITHUB_TOKEN is missing"
  exit 1
fi

if [[ -z "$JIRA_USERNAME" || -z "$JIRA_API_TOKEN" ]]; then
  echo "ERROR: JIRA_USERNAME or JIRA_API_TOKEN is missing"
  exit 1
fi

if [[ -z "$PR_TITLE" ]]; then
  echo "ERROR: PR_TITLE is missing"
  exit 1
fi

if [[ -z "$BASE_BRANCH" ]]; then
  echo "ERROR: BASE_BRANCH is missing"
  exit 1
fi

echo "PR Title: $PR_TITLE"
echo "Target Branch: $BASE_BRANCH"

# Determine which validations apply to the target branch
validate_impact=0
validate_fix_version=0

case "$BASE_BRANCH" in
  dev)
    validate_impact=1
    ;;
  uat|pprod)
    validate_fix_version=1
    ;;
  *)
    echo "No Jira validation required for branch '$BASE_BRANCH'."
    exit 0
    ;;
esac

# Extract Jira Ticket ID from PR title
JIRA_TICKET=$(echo "$PR_TITLE" | sed -E 's/^.*((CORE|LDHUB|CTW)-[0-9]+).*$/\1/' | sed '/ /d')

if [[ -z "$JIRA_TICKET" || "$JIRA_TICKET" == "$PR_TITLE" ]]; then
  echo "ERROR: No Jira ticket ID found in PR title."
  echo "Expected format: CORE-1234 / LDHUB-1234 / CTW-1234"
  exit 1
fi

echo "Jira Ticket Found: $JIRA_TICKET"

# Build Jira fields list based on required validations
jira_fields=()
if [[ "$validate_impact" -eq 1 ]]; then
  jira_fields+=("$IMPACT_FIELD_ID")
fi
if [[ "$validate_fix_version" -eq 1 ]]; then
  jira_fields+=("fixVersions")
fi

jira_fields_param=$(IFS=,; echo "${jira_fields[*]}")
JIRA_URL="${JIRA_BASE_URL}/rest/api/2/issue/${JIRA_TICKET}?fields=${jira_fields_param}"

response=$(curl -s -u "$JIRA_USERNAME:$JIRA_API_TOKEN" \
  -X GET -H "Content-Type: application/json" "${JIRA_URL}")

# Check if Jira ticket exists
jira_key=$(echo "$response" | jq -r '.key // empty')

if [[ -z "$jira_key" ]]; then
  echo "ERROR: Jira ticket not found or API issue."
  echo "$response"
  exit 1
fi

validation_failed=0

if [[ "$validate_impact" -eq 1 ]]; then
  impact_value=$(echo "$response" | jq ".fields.${IMPACT_FIELD_ID}")

  if echo "$impact_value" | jq -e '(. == null) or (. == []) or (. == {}) or (tostring | length == 0)' > /dev/null; then
    echo "ERROR: You have not added 'Impact Areas' in Jira ticket ($JIRA_TICKET). Please add it and retry."
    validation_failed=1
  else
    echo "SUCCESS: Impact Areas is added in Jira ticket ($JIRA_TICKET)."
  fi
fi

if [[ "$validate_fix_version" -eq 1 ]]; then
  fix_versions=$(echo "$response" | jq '.fields.fixVersions')

  if echo "$fix_versions" | jq -e '(. == null) or (. == [])' > /dev/null; then
    echo "ERROR: You have not added 'Fix Version' in Jira ticket ($JIRA_TICKET). Please add it and retry."
    validation_failed=1
  else
    fix_version_names=$(echo "$fix_versions" | jq -r '[.[].name] | join(", ")')
    echo "SUCCESS: Fix Version is added in Jira ticket ($JIRA_TICKET): $fix_version_names"
  fi
fi

if [[ "$validation_failed" -eq 1 ]]; then
  exit 1
fi
