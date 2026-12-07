#!/usr/bin/env bash
# Delete every qualification of one lead. Needs the PROJECT_ADMIN role.
set -euo pipefail
gateway_url="<gateway-url>"
project_slug="<project-slug>"
leadId="lead-1001"
: "${K9O_OPERATOR_TOKEN:?Set K9O_OPERATOR_TOKEN to an operator token.}"

curl --silent --show-error --write-out '\nHTTP %{http_code}\n' \
  --request DELETE \
  --header "Authorization: Bearer ${K9O_OPERATOR_TOKEN}" \
  "${gateway_url}/@${project_slug}/extensions/sales-lead-qualification-agent/api/leads/${leadId}/qualifications"
