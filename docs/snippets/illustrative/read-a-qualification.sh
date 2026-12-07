#!/usr/bin/env bash
# Read one qualification. Needs the PROJECT_VIEWER role.
set -euo pipefail
gateway_url="<gateway-url>"
project_slug="<project-slug>"
qualificationId="<qualification-id>"
: "${K9O_OPERATOR_TOKEN:?Set K9O_OPERATOR_TOKEN to an operator token.}"

curl --silent --show-error --write-out '\nHTTP %{http_code}\n' \
  --request GET \
  --header "Authorization: Bearer ${K9O_OPERATOR_TOKEN}" \
  "${gateway_url}/@${project_slug}/extensions/sales-lead-qualification-agent/api/qualifications/${qualificationId}"
