# Sales Lead Qualification Agent: usage guide

Tasks in the order an integrator and an operator do them. The first task ends in a stored qualification you can read; the rest build on it. For field details see [api-reference.md](api-reference.md). For limits and stored data see [README.md](README.md).

Every snippet uses these placeholders. Fill them before you run a snippet:

| Placeholder | Meaning |
|---|---|
| `<gateway-url>` | The base address of your Kilimanjaro gateway. |
| `<project-slug>` | The slug of the project the extension is installed in. |
| `K9O_OPERATOR_TOKEN` | Environment variable that holds an operator token. Never write the token into a file. |
| `<qualification-id>` | A `qualification_id` returned by a qualify call. |

Operators reach this extension only through the extension forwarder, signed in with a Console or CLI session. A personal access token is refused.

## Tasks

0. [Create the collections](#0-create-the-collections)
1. [Send the first lead and read the result](#1-send-the-first-lead-and-read-the-result)
2. [Read results back](#2-read-results-back)
3. [Qualify many leads at once](#3-qualify-many-leads-at-once)
4. [Erase a lead's records](#4-erase-a-leads-records)
5. [Change what the agent is told](#5-change-what-the-agent-is-told)

## 0. Create the collections

An operator creates the collection before the first call; the extension does not create it. In the Console, open Data > Collections and create:

| Collection | Used for |
|---|---|
| `lead_qualifications` | One record per qualification run (write, read and delete on this one collection). |

Until it exists, every route that reaches it answers 409 `COLLECTION_MISSING` with the collection name in the body.

## 1. Send the first lead and read the result

Reader: integrator.

**Goal.** Send one lead and see its BANT score, win probability and suggested next step, stored in the project's `lead_qualifications` collection.

**Before you start.**

- The extension is installed in the project.
- You hold an operator token with the `PROJECT_EDITOR` role or higher, in `K9O_OPERATOR_TOKEN`.
- The documents collection `lead_qualifications` exists in the project. The qualification is the agent's own score and is stored directly, with no approval step.

**Steps.**

1. Call `POST /leads/qualify` with `Authorization: Bearer <operator-token>` and the lead as a JSON body. `lead_id`, `company_name`, `contact_name`, `contact_email`, `source` and `message` are required. The other fields are optional. Field rules are in the [reference](api-reference.md#post-leadsqualify).
2. Read the response. On HTTP 200 (or 202, see the check below) it carries `qualification_id` (a generated UUID), `lead_id`, `status`, `bant_score` (0 to 100), `win_probability` (0 to 1), `suggested_next_step` and `reasoning`. The scores come from the model and differ between calls.
3. Keep the `qualification_id`. You use it in task 2.

**Check.** The response has `status: "stored"`. `GET /qualifications/<qualification-id>` answers 200 with the stored record (task 2). If a project approval policy holds writes to the collection, the response is HTTP 202 with `status: "queued"` and `pending_change_id`: the record is stored when that change is applied, and until then the read answers 404.

**When it goes wrong.**

- 422 `SALES_LEAD_QUALIFICATION_AGENT_EMAIL_MISSING`: the lead has no `contact_email`. Send it.
- 400 `K9O_VALIDATION_ERROR`: the message names the field that is missing, too long or the wrong type.
- 422 `SALES_LEAD_QUALIFICATION_AGENT_MODEL_OUTPUT_INVALID` or 502 `SALES_LEAD_QUALIFICATION_AGENT_INFERENCE_FAILED`: the model answered with something unusable, or the call failed. Nothing was stored. Send the lead again.
- 502 `SALES_LEAD_QUALIFICATION_AGENT_WRITE_FAILED`: the record was not stored. Check that the `lead_qualifications` collection exists and the extension holds its grants, then send the lead again.
- 202 with `status: "queued"`: a project approval policy that reviews writes to the collection holds the record. The response carries the change id as `pending_change_id`. Do not send the lead again, because that queues a second change. The record is stored when the change is applied.

Every failure returns the envelope `{ "ok": false, "error", "code" }`; the [reference](api-reference.md#6-errors) lists each code.

**Next.** [Read results back](#2-read-results-back).

## 2. Read results back

Reader: integrator.

**Goal.** Read one qualification, then a lead's history.

**Before you start.** At least one qualification from task 1. An operator token with the `PROJECT_VIEWER` role or higher.

**Steps.**

1. Set `qualification_id` in `snippets/illustrative/read-a-qualification.sh` (curl twin: `snippets/illustrative/read-a-qualification.sh`) and run it.

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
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
```

The agent answers HTTP 200 with the stored record. Its fields are in the [reference](api-reference.md#get-qualificationsqualification_id).

2. Run `snippets/illustrative/read-score-history.sh` (curl twin: `snippets/illustrative/read-score-history.sh`). It asks for the last 2 qualifications of one lead. Without `last_n` you get 5; the largest value is 100.

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
#!/usr/bin/env bash
# Read a lead's qualifications, newest first. Needs the PROJECT_VIEWER role.
set -euo pipefail
gateway_url="<gateway-url>"
project_slug="<project-slug>"
leadId="lead-1001"
: "${K9O_OPERATOR_TOKEN:?Set K9O_OPERATOR_TOKEN to an operator token.}"

curl --silent --show-error --write-out '\nHTTP %{http_code}\n' \
  --request GET \
  --header "Authorization: Bearer ${K9O_OPERATOR_TOKEN}" \
  "${gateway_url}/@${project_slug}/extensions/sales-lead-qualification-agent/api/leads/${leadId}/score-history?last_n=2"
```

The agent answers HTTP 200 with `lead_id` and `points`, newest first. Each point holds `qualified_at`, `bant_score`, `win_probability` and `suggested_next_step` ([reference](api-reference.md#get-leadslead_idscore-history)).

**Check.** Each point is a stored record. A lead with no record has `points: []`.

**When it goes wrong.**

- 404 `SALES_LEAD_QUALIFICATION_AGENT_QUALIFICATION_NOT_FOUND`: the id is wrong.

- 400 `K9O_VALIDATION_ERROR` with `last_n must be an integer from 1 to 100`: send a whole number from 1 to 100.
- 502 `SALES_LEAD_QUALIFICATION_AGENT_READ_FAILED`: the collection read failed. Call again.

**Next.** [Qualify many leads at once](#3-qualify-many-leads-at-once).

## 3. Qualify many leads at once

Reader: integrator.

**Goal.** Qualify 2 to 25 leads in one call and see which ones failed.

**Before you start.** Task 1 works. An operator token with the `PROJECT_EDITOR` role or higher.

**Steps.**

1. Run `snippets/illustrative/batch-qualify-leads.sh` (curl twin: `snippets/illustrative/batch-qualify-leads.sh`). The body is `{ "leads": [ ... ] }` with 1 to 25 leads shaped as in task 1.

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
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
```

2. Read the answer. The agent runs 5 model calls at a time. One lead failing does not stop the others. The answer holds `batch_id`, `lead_count`, `succeeded`, `queued`, `failed`, `not_started` and one entry per lead in `results`. A lead with `ok: true` has `qualification_id`, `status` (`stored`, or `queued` with its `pending_change_id` when an approval policy holds the write) and `bant_score`; a lead with `ok: false` has `status` `failed` and a `code` ([reference](api-reference.md#post-leadsbatch-qualify)).
3. Send the leads whose `ok` is `false` again. Do not send a `queued` lead again.

**Check.** `succeeded + queued + failed + not_started` equals `lead_count`. Each lead with `status: "stored"` has its own stored record; a `queued` lead is stored when its change is applied.

**When it goes wrong.**

- `not_started` above 0 (`status: "not_started"`): the call stopped starting new leads when less than 8 s of its 25 s budget remained. Send those leads again in a smaller batch.
- 400 `K9O_VALIDATION_ERROR` with `leads must hold 1 to 25 entries`: split the list.
- 422 `SALES_LEAD_QUALIFICATION_AGENT_EMAIL_MISSING` with `leads[1]: contact_email is required to qualify a lead`: one lead is invalid. The whole call is refused before any lead is scored. Fix that lead and send again.

**Next.** [Read results back](#2-read-results-back).

## 4. Erase a lead's records

Reader: operator.

**Goal.** Delete every qualification that holds a lead's `lead_id`, to answer an erasure request.

**Before you start.** An operator token with the `PROJECT_ADMIN` role. You know the `lead_id` you sent.

**Steps.**

1. Run `snippets/illustrative/erase-a-lead.sh` (curl twin: `snippets/illustrative/erase-a-lead.sh`).

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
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
```

The agent answers HTTP 200 with `lead_id` and `deleted`, the number of records it deleted.

2. Delete the lead's own data from the sources you took it from. The agent stored none of it, apart from the `lead_id` in the qualification records.

**Check.** Call `GET /leads/<lead-id>/score-history`: `points` is empty. A second erase call answers `deleted: 0`.

**When the platform erases a subject.** The platform calls the agent's erasure hook, `POST /erasure`, which no operator can call. The collection's `lead_id` holds the id you sent, so the platform cannot match it to the subject. The hook deletes the records whose `lead_id` equals the subject's platform id and answers with `outcome.deleted`, and `outcome.not_found: 1` when nothing matched. Rows keyed by your own `lead_id` stay. If the receipt shows `not_found`, erase them with `DELETE /leads/<lead-id>/qualifications` for each `lead_id` that belongs to the subject.

**When it goes wrong.**

- 409 `SALES_LEAD_QUALIFICATION_AGENT_ERASE_QUEUED`: a project approval policy queued the delete instead of applying it. The erasure is not complete. Approve the queued change, or lift the policy, and call again.
- 502 `SALES_LEAD_QUALIFICATION_AGENT_ERASE_FAILED`: a delete failed. Call again; records already deleted stay deleted. One call removes at most 5,000 records, so call again if a lead has more.

**Next.** [Send the first lead and read the result](#1-send-the-first-lead-and-read-the-result) for the next lead.

## 5. Change what the agent is told

Reader: integrator.

**Goal.** Decide what the model sees about a lead.

**Before you start.** Task 1 works.

**Steps.**

1. Know what the model reads: `company_name`, `company_size`, `annual_revenue`, `industry`, `contact_name`, `contact_title`, `contact_email`, `source` and the first 2,000 characters of `message`. A field left out or null is shown to the model as unknown.
2. To change what the agent weighs, change the lead you send. Put the facts that matter for budget, authority, need and timeline in `message` or in `source`, within the first 2,000 characters.
3. To keep a personal detail away from the model, leave the field out, except `contact_email`, which is required.

The agent has no setting for the instructions it gives the model and no way to name a model in the request. The model is the one the `default_inference_model` install setting names (`phi-3-mini` unless changed), on every call.

**Check.** Qualify the same lead with and without the change and compare `reasoning`.

**When it goes wrong.**

- The score does not move when you add detail after the first 2,000 characters of `message`: move the detail earlier.

**Next.** [Read results back](#2-read-results-back).
