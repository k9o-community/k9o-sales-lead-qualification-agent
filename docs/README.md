# Sales Lead Qualification Agent

The Sales Lead Qualification Agent reads one inbound sales lead that you send in a request, asks a language model to score it on BANT (Budget, Authority, Need, Timeline), and stores the result in the project's `lead_qualifications` collection. It scores and stores its own score; it does not route leads, write to a CRM or contact anyone.

This page is for evaluators and integrators. Operators also need [api-reference.md](api-reference.md) and section [5. Troubleshooting](#5-troubleshooting).

## Contents

1. [Quick start](#1-quick-start)
2. [What it does and does not do](#2-what-it-does-and-does-not-do)
3. [Requirements](#3-requirements)
4. [Install and configure](#4-install-and-configure)
5. [Troubleshooting](#5-troubleshooting)
6. [What it stores and where it sends data](#6-what-it-stores-and-where-it-sends-data)
7. [Limits](#7-limits)
8. [Placeholders](#8-placeholders)
9. [Where to go next](#9-where-to-go-next)

## 1. Quick start

You need these in place before you call a route:

- The extension is installed and enabled in the project (section 4).
- You hold an operator token with the `PROJECT_EDITOR` role or higher for the project.
- The documents collection `lead_qualifications` exists in the project and the extension holds its grants (section 3).
- You have filled the placeholders in section 8: `<gateway-url>`, `<project-slug>` and the operator token.

The first route you call is `POST /leads/qualify`. It needs `lead_id` (1 to 128 characters), `company_name` (1 to 200), `contact_name` (1 to 200), `contact_email` (at most 320 characters, contains `@`), `source` (1 to 100) and `message` (at most 10,000; may be empty). The other fields are optional. The response carries `qualification_id`, `status: "stored"` and the model's score; `GET /qualifications/{qualification_id}` answers 200 with the stored record straight away. Fields, limits and errors are in [api-reference.md](api-reference.md#post-leadsqualify). The first task in [usage-guide.md](usage-guide.md#1-send-the-first-lead-and-read-the-result) walks through it.

Set `K9O_GATEWAY_URL`, `K9O_PROJECT_SLUG` and `K9O_OPERATOR_TOKEN` ([Placeholders](#8-placeholders)), then make the first call:

Illustrative: shows the shape of the call. Replace the placeholders for your project.

```sh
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
```

Next: the [usage guide](usage-guide.md) and the [snippets](snippets/).

## 2. What it does and does not do

It does:

- Score one lead per call: a BANT score (integer, 0 to 100), a win probability (0 to 1), a suggested next step (`qualify_call`, `demo`, `trial`, `nurture` or `disqualify`) and a reasoning text of at most 280 characters.
- Qualify up to 25 leads in one call, at most 5 model calls at a time.
- Store every qualification directly in the project's `lead_qualifications` collection. The collection holds only the agent's own score, so it is written directly with no approval step.
- Read qualifications back: one by id, or a lead's score history, newest first.
- Delete every qualification of one lead, for an erasure request.
- Answer the platform's subject-erasure hook: it deletes the records whose `lead_id` is the subject's platform id and reports the rows it could not match, so an erasure receipt never shows a silent zero.
- Use the model the `default_inference_model` install setting names (`phi-3-mini` unless changed), and only when `inference_models_allowlist` lists it. The model is not read from the request.

It does not:

- Take leads from a source. The lead is the request body; the agent does not read form submissions, a CRM, a CSV file or a `leads` collection, and it never writes to your own `leads` rows.
- Enrich a lead. It scores only the fields you send. `enriched_at` is accepted, and it is neither stored nor sent to the model.
- Apply BANT criteria that you define. The model reads the lead and returns a score; there are no per-project weights, signal lists or thresholds.
- Sort leads into Hot, Warm or Cold groups, detect duplicates, write a summary, or create or update CRM records.
- Act on its own score. It changes no record outside `lead_qualifications`: nothing is routed, assigned or sent. If you want something to happen after a lead is scored, that is your own workflow's choice; the agent does not look for one.
- Show a Console page. The agent has no Console surface; you call it through its routes.
- Emit audit events or notifications of its own, run on a schedule, or accept webhooks.

### Routes at a glance

Every route is under `<gateway-url>/@<project-slug>/extensions/sales-lead-qualification-agent/api`.

| Route | Role | Does |
|---|---|---|
| `POST /leads/qualify` | `PROJECT_EDITOR` | Qualify one lead and store the result. |
| `POST /leads/batch-qualify` | `PROJECT_EDITOR` | Qualify 1 to 25 leads. |
| `GET /qualifications/{qualification_id}` | `PROJECT_VIEWER` | Read one qualification. |
| `GET /leads/{lead_id}/score-history` | `PROJECT_VIEWER` | Read a lead's qualifications, newest first. |
| `DELETE /leads/{lead_id}/qualifications` | `PROJECT_ADMIN` | Delete a lead's qualifications. |
| `POST /erasure` | the platform only | Subject-erasure hook: delete what matches the subject, report the rows that do not. |

## 3. Requirements

| Need | Detail |
|---|---|
| Project | A Kilimanjaro project with the extension installed. |
| Operator token | A token for an operator of the project. The roles each route needs are in ["Routes at a glance"](#routes-at-a-glance). |
| Collection | The documents collection `lead_qualifications` (see [section 6](#6-what-it-stores-and-where-it-sends-data)). |
| Model | The manifest lists `phi-3-mini` (default) and `mistral-7b`. The agent asks for the model the `default_inference_model` install setting names (`phi-3-mini` unless changed). |
| Vault secrets | None. The agent holds no credentials. |
| Permissions it holds | `documents write`, `documents read` and `documents delete` on `lead_qualifications` only; `ai generate`, used with `phi-3-mini` and `mistral-7b`. It holds no write grant on any other collection, and none on your `leads` rows. |
| To run the snippets | `curl`. |

## 4. Install and configure

Install the extension from the project's extension catalogue. It runs with its defaults and nothing to configure. Three install settings, all protected, change which model is used and whether model calls try to emit an audit event:

| Setting | Default | Meaning |
|---|---|---|
| `inference_models_allowlist` | `phi-3-mini` | The models a qualification may call (`phi-3-mini`, `mistral-7b`). |
| `default_inference_model` | `phi-3-mini` | The model every qualification uses; it must be on the allowed list. |
| `audit_inference_execution_enabled` | off | When on, each model call tries to emit one audit event; the platform stores none yet. |

The settings are read again on every request. If they cannot be read or one is not valid, the request answers 503 and nothing is sent to the model. If the default model is not on the allowed list, it answers 409. The instructions the agent sends to the model are fixed in the extension. No setting changes them.

## 5. Troubleshooting

| You see | Cause | Fix |
|---|---|---|
| 422 `SALES_LEAD_QUALIFICATION_AGENT_EMAIL_MISSING` | `contact_email` is absent, null or empty. | Send the lead's email address. |
| 400 `K9O_VALIDATION_ERROR` | A field is missing, too long or the wrong type; the message names the field. | Fix the field. In a batch the message starts `leads[<index>]:`. |
| 404 `SALES_LEAD_QUALIFICATION_AGENT_QUALIFICATION_NOT_FOUND` | No record has this id. | Check the `qualification_id` the qualify call returned. |
| 422 `SALES_LEAD_QUALIFICATION_AGENT_MODEL_OUTPUT_INVALID` | The model's answer was not JSON with a valid score, probability, next step and reasoning. | Send the lead again. Nothing was stored. |
| 502 `SALES_LEAD_QUALIFICATION_AGENT_INFERENCE_FAILED` | The model call failed. | Send the lead again. |
| 503 `SALES_LEAD_QUALIFICATION_AGENT_SETTINGS_UNAVAILABLE` | The install settings could not be read or one is not valid. Nothing was sent to the model. | Send the lead again; if it persists, check the install settings. |
| 409 `SALES_LEAD_QUALIFICATION_AGENT_SETTING_REFUSES_QUALIFICATION` | The default model is not on the allowed models list. Nothing was sent to the model. | Correct the install settings. |
| 202 with `status: "queued"` | A project approval policy on the collection holds the write. Nothing is stored yet. The response carries `pending_change_id`. | Do not send the lead again: that queues a second change. The record is stored when the change is applied. |
| 502 `SALES_LEAD_QUALIFICATION_AGENT_WRITE_FAILED` | The record was not stored: the write failed. | Check that the `lead_qualifications` collection exists in the project and that the extension holds its grants, then send again. |
| 409 `SALES_LEAD_QUALIFICATION_AGENT_ERASE_QUEUED` | A project approval policy queued the delete. The erasure is not complete. | Approve the queued change, or remove the policy, then call again. |
| 502 `SALES_LEAD_QUALIFICATION_AGENT_ERASE_FAILED` | A delete failed part-way. | Call again. Records already deleted stay deleted. |
| A batch answers 200 with `not_started` above 0 | The batch ran out of its 25 s budget. | Send the `not_started` leads again. |

## 6. What it stores and where it sends data

**Stored.** One document per qualification run in the project's `lead_qualifications` collection, written by the agent directly, with no approval step of its own. If a project approval policy holds writes to the collection, the write is queued: the response is 202 with `status: "queued"` and `pending_change_id`, and the record is stored when that change is applied. The agent holds a write grant on this one collection and on no other. The extension declares no table, schema or index for it. The agent writes these fields:

| Field | Type | Meaning |
|---|---|---|
| `qualification_id` | string | The id returned as `qualification_id`. |
| `lead_id` | string | Your `lead_id`. |
| `bant_score` | integer | 0 to 100. |
| `win_probability` | number | 0 to 1. |
| `suggested_next_step` | string | One of the five next steps. |
| `qualification_reasoning` | string | At most 280 characters. |
| `qualification_model` | string | `phi-3-mini` or `mistral-7b`. |
| `qualification_at` | ISO 8601 timestamp | When the qualification was made. |

The extension sets no retention period. Documents stay until you delete them with the erase route or by other means. The lead itself (company, contact name, email, message) is not stored by the agent.

**Erasure.** `lead_id` is the id you send, not an email and not a platform user id, so the platform declares the collection `external` and calls the agent's erasure hook when a subject is erased. The hook deletes records whose `lead_id` equals the subject's platform id and answers `deleted` with the count it removed, or `not_found: 1` when nothing matched the subject. Rows keyed by your own `lead_id` are erased with the erase route, by `lead_id`.

**Sent.** The agent calls no host of its own. It sends one prompt per lead to the gateway's AI route, which runs the model. The prompt holds `company_name`, `company_size`, `annual_revenue`, `industry`, `contact_name`, `contact_title`, `contact_email`, `source` and the first 2,000 characters of `message`. `lead_id` and `enriched_at` are not sent.

## 7. Limits

| Limit | Value |
|---|---|
| Leads per batch call | 1 to 25 |
| Model calls at once in a batch | 5 |
| Time a batch spends | A lead starts only while 8 s of a 25 s budget remain. Leads that did not start are returned as `not_started`. |
| `lead_id`, `qualification_id` | 1 to 128 characters |
| `company_name`, `contact_name`, `contact_title` | 1 to 200 characters (`contact_title` may be null) |
| `contact_email` | at most 320 characters, contains `@` |
| `source` | 1 to 100 characters |
| `industry` | at most 100 characters |
| `message` | at most 10,000 characters; the first 2,000 reach the model |
| `enriched_at` | at most 64 characters |
| `company_size`, `annual_revenue` | number, 0 or more, or null |
| `last_n` (score history) | integer, 1 to 100, default 5 |
| Rows read for a score history | 1,000 per lead, then the newest `last_n` are returned |
| Records one erase call removes | up to 5,000 (50 rounds of 100) |
| Model output | `maxTokens` 256, temperature 0.2 |

The extension sets no rate limit and no request body cap of its own.

## 8. Placeholders

Placeholders used in these pages:

| Placeholder | Meaning |
|---|---|
| `<gateway-url>` | The base address of your Kilimanjaro gateway. |
| `<project-slug>` | The slug of the project the extension is installed in. |
| `<operator-token>` | An operator token. The snippets read it from the environment variable `K9O_OPERATOR_TOKEN`. It is the access token from a Console sign-in or from CLI device login. A personal access token is refused. |
| `<qualification-id>` | The `qualification_id` returned by a qualify call. |

The snippets read these environment variables:

| Variable | Value |
|---|---|
| `K9O_GATEWAY_URL` | The value of `<gateway-url>`. |
| `K9O_PROJECT_SLUG` | The value of `<project-slug>`. |
| `K9O_OPERATOR_TOKEN` | An operator token for the project. |

## 9. Where to go next

- [usage-guide.md](usage-guide.md): send a lead, read results, erase a lead's records.
- [api-reference.md](api-reference.md): every route, collection, setting and error.
