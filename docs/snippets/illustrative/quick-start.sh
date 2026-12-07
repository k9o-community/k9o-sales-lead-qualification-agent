#!/usr/bin/env bash
# Qualify one lead and store the result. Needs the PROJECT_EDITOR role.
set -euo pipefail
gateway_url="<gateway-url>"
project_slug="<project-slug>"
: "${K9O_OPERATOR_TOKEN:?Set K9O_OPERATOR_TOKEN to an operator token.}"

curl --silent --show-error --write-out '\nHTTP %{http_code}\n' \
  --request POST \
  --header "Authorization: Bearer ${K9O_OPERATOR_TOKEN}" \
  --header "Content-Type: application/json" \
  --data '{
  "lead_id": "lead-1001",
  "company_name": "Northwind Traders",
  "company_size": 120,
  "industry": "logistics",
  "annual_revenue": 18000000,
  "contact_name": "Dana Reyes",
  "contact_email": "dana@northwind.example",
  "contact_title": "VP Operations",
  "source": "demo_request",
  "message": "We want to replace our spreadsheet routing by Q3. Budget is approved. Can we book a call?"
}' \
  "${gateway_url}/@${project_slug}/extensions/sales-lead-qualification-agent/api/leads/qualify"
