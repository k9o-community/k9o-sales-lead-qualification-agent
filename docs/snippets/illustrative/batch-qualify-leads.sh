#!/usr/bin/env bash
# Qualify up to 25 leads in one call. Needs the PROJECT_EDITOR role.
set -euo pipefail
gateway_url="<gateway-url>"
project_slug="<project-slug>"
: "${K9O_OPERATOR_TOKEN:?Set K9O_OPERATOR_TOKEN to an operator token.}"

curl --silent --show-error --write-out '\nHTTP %{http_code}\n' \
  --request POST \
  --header "Authorization: Bearer ${K9O_OPERATOR_TOKEN}" \
  --header "Content-Type: application/json" \
  --data '{
  "leads": [
    {
      "lead_id": "lead-1001",
      "company_name": "Northwind Traders",
      "contact_name": "Dana Reyes",
      "contact_email": "dana@northwind.example",
      "source": "demo_request",
      "message": "Budget is approved. Can we book a call?"
    },
    {
      "lead_id": "lead-1002",
      "company_name": "Fabrikam",
      "contact_name": "Lee Park",
      "contact_email": "lee@fabrikam.example",
      "source": "website_form",
      "message": "Just reading about your routing features."
    }
  ]
}' \
  "${gateway_url}/@${project_slug}/extensions/sales-lead-qualification-agent/api/leads/batch-qualify"
