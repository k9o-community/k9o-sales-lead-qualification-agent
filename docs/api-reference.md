# Sales Lead Qualification Agent: API reference

For operators and integrators. Everything the extension exposes is here. Checked against the extension's manifest, its OpenAPI file and its route code.

Every route is called at `<gateway-url>/@<project-slug>/extensions/sales-lead-qualification-agent/api` with the header `Authorization: Bearer <operator-token>`. Bodies are JSON. The snippets read the token from the environment variable `K9O_OPERATOR_TOKEN`.

## Contents

1. [Functions](#1-functions)
2. [Routes](#2-routes)
3. [Tables](#3-tables)
4. [Settings](#4-settings)
5. [Events the extension writes](#5-events-the-extension-writes)
6. [Errors](#6-errors)

The extension has no schedules and no webhooks.

## 1. Functions

### `bff`

The one function the extension packages. It hosts the five routes in section 2 and is reached only through them.

| | |
|---|---|
| Called by | the gateway, on behalf of an operator calling a route |
| Needs | the role of the route being called |
| Idempotent | no |
| Limits | none set by the extension |

## 2. Routes

Every route needs an operator token. The gateway checks the role before the function runs. Errors share one envelope: `{ "ok": false, "error": string, "code": string }`. A request that fails the gateway's own checks (no token, role too low) is answered by the gateway; its codes are not listed here.

A failure also carries `message` (the same text as `error`) and `context` (the other fields of the failure).

### `POST /leads/qualify`

Scores one lead and stores the result in `lead_qualifications`.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_EDITOR`, in the project the token belongs to |
| Idempotent | no. Each call makes a new `qualification_id` and a new record. |
| Limits | `message` 10,000 characters; no other cap set by the extension |

**Input** (JSON body)

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `lead_id` | string | yes | | 1 to 128 characters. |
| `company_name` | string | yes | | 1 to 200 characters. |
| `company_size` | number or null | no | null | Employees. 0 or more. |
| `industry` | string or null | no | null | At most 100 characters. |
| `annual_revenue` | number or null | no | null | USD. 0 or more. |
| `contact_name` | string | yes | | 1 to 200 characters. |
| `contact_email` | string | yes | | At most 320 characters, contains `@`. Absent, null or empty gives `SALES_LEAD_QUALIFICATION_AGENT_EMAIL_MISSING`. |
| `contact_title` | string or null | no | null | At most 200 characters. |
| `source` | string | yes | | 1 to 100 characters, for example `website_form`, `demo_request`, `trial_signup`, `partner_referral`. Any value is accepted. |
| `message` | string | yes | | At most 10,000 characters; the first 2,000 reach the model. May be empty. |
| `enriched_at` | string or null | no | null | At most 64 characters. Accepted and not used. |

**Output** (HTTP 200 when `status` is `stored`, HTTP 202 when it is `queued`)

| Field | Type | Notes |
|---|---|---|
| `qualification_id` | string | UUID generated for this call. |
| `lead_id` | string | Echo of the input. |
| `status` | string | `stored`: the qualification is in the `lead_qualifications` collection. `queued`: a project approval policy holds the write, nothing is stored yet, and the record is stored when the pending change is applied. |
| `pending_change_id` | string or null | Only when `status` is `queued`: the pending change the gateway returned. |
| `bant_score` | integer | 0 to 100. |
| `win_probability` | number | 0 to 1. |
| `suggested_next_step` | string | `qualify_call`, `demo`, `trial`, `nurture` or `disqualify`. |
| `reasoning` | string | At most 280 characters. |
| `audit` | string | `failed`, only when the install setting `audit_inference_execution_enabled` is on and the platform refused the audit event for the model call. The qualification is not affected. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | The body is not an object, or a field fails its rule. | Fix the field the message names. |
| `SALES_LEAD_QUALIFICATION_AGENT_SETTINGS_UNAVAILABLE` | 503 | The install settings could not be read or one is not valid; nothing was sent to the model. | Send again. |
| `SALES_LEAD_QUALIFICATION_AGENT_SETTING_REFUSES_QUALIFICATION` | 409 | The default model is not in the allowed models; nothing was sent to the model. | Correct the install setting. |
| `SALES_LEAD_QUALIFICATION_AGENT_EMAIL_MISSING` | 422 | `contact_email` is absent, null or empty. | Send the email. |
| `SALES_LEAD_QUALIFICATION_AGENT_MODEL_OUTPUT_INVALID` | 422 | The model's answer is not a JSON object with an integer score from 0 to 100, a probability from 0 to 1, a next step from the list and a non-empty reasoning. | Send again. |
| `SALES_LEAD_QUALIFICATION_AGENT_INFERENCE_FAILED` | 502 | The model call failed. | Send again. |
| `SALES_LEAD_QUALIFICATION_AGENT_WRITE_FAILED` | 502 | The record was not stored: the write failed. A write held by an approval policy is not this error; it answers 202 `queued`. | Check the collection and the extension's grants, then send again. |

**Example**: `snippets/illustrative/qualify-a-lead.sh`, `snippets/illustrative/qualify-a-lead.sh`.

### `POST /leads/batch-qualify`

Scores 1 to 25 leads, at most 5 model calls at a time.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_EDITOR` |
| Idempotent | no |
| Limits | 25 leads; a lead starts only while 8 s of a 25 s budget remain |

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `leads` | array of lead objects | yes | | 1 to 25 entries. Each entry follows the input table of `POST /leads/qualify`. |

All leads are checked first. If one is invalid, the call is refused and no lead is scored; the message starts `leads[<index>]:`. The install settings are then read once for the whole call: if they cannot be read, or the default model is not in the allowed models, the call answers 503 `SALES_LEAD_QUALIFICATION_AGENT_SETTINGS_UNAVAILABLE` or 409 `SALES_LEAD_QUALIFICATION_AGENT_SETTING_REFUSES_QUALIFICATION` and no lead is sent to the model.

**Output** (HTTP 200)

| Field | Type | Notes |
|---|---|---|
| `batch_id` | string | UUID generated for this call. |
| `lead_count` | integer | Leads in the request. |
| `succeeded` | integer | Leads with `status: "stored"`. |
| `queued` | integer | Leads whose write a project approval policy holds; each has its `pending_change_id`. Not a failure. |
| `failed` | integer | Leads whose model call, validation or write failed. `succeeded + queued + failed + notStarted` equals `lead_count`. |
| `not_started` | integer | Leads the call ran out of time for. Send them again. |
| `audit` | string | `failed`, only when the install setting `audit_inference_execution_enabled` is on and the platform refused the audit event for at least one model call. The results are not affected. |
| `results` | array | One entry per lead, in request order. |
| `results[].lead_id` | string | Echo. |
| `results[].ok` | boolean | True when the record was stored or queued. |
| `results[].status` | string | `stored`, `queued`, `failed` or `not_started`. |
| `results[].pending_change_id` | string or null | When `status` is `queued`. |
| `results[].qualification_id` | string | When `ok` is true. |
| `results[].bant_score` | integer | When `ok` is true. |
| `results[].suggested_next_step` | string | When `ok` is true. |
| `results[].code` | string | When `status` is `failed`: `SALES_LEAD_QUALIFICATION_AGENT_INFERENCE_FAILED`, `SALES_LEAD_QUALIFICATION_AGENT_MODEL_OUTPUT_INVALID` or `SALES_LEAD_QUALIFICATION_AGENT_WRITE_FAILED`. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `leads` is not an array, holds 0 or more than 25 entries, or a lead fails a rule. | Fix the request. |
| `SALES_LEAD_QUALIFICATION_AGENT_EMAIL_MISSING` | 422 | A lead has no `contact_email`. | Fix that lead. |

**Example**: `snippets/illustrative/batch-qualify-leads.sh`, `snippets/illustrative/batch-qualify-leads.sh`.

### `GET /qualifications/{qualification_id}`

Reads one qualification.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_VIEWER` |
| Idempotent | yes (read only) |
| Limits | none |

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `qualification_id` | string (path) | yes | | 1 to 128 characters. |

**Output** (HTTP 200)

| Field | Type | Notes |
|---|---|---|
| `qualification_id` | string | |
| `lead_id` | string | |
| `bant_score` | number | |
| `win_probability` | number | |
| `suggested_next_step` | string | |
| `reasoning` | string | |
| `model` | string | `phi-3-mini` or `mistral-7b`, as the install setting named it. |
| `qualified_at` | ISO 8601 timestamp | When the qualification was made. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | The id is empty or longer than 128 characters. | Send a valid id. |
| `SALES_LEAD_QUALIFICATION_AGENT_QUALIFICATION_NOT_FOUND` | 404 | No record has this id. | Check the id. |
| `SALES_LEAD_QUALIFICATION_AGENT_READ_FAILED` | 502 | The read failed. | Call again. |

**Example**: `snippets/illustrative/read-a-qualification.sh`, `snippets/illustrative/read-a-qualification.sh`.

### `GET /leads/{lead_id}/score-history`

Reads a lead's qualifications, newest first.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_VIEWER` |
| Idempotent | yes (read only) |
| Limits | reads at most 1,000 records of the lead, then returns the newest `last_n` |

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `lead_id` | string (path) | yes | | 1 to 128 characters. |
| `last_n` | integer (query) | no | 5 | 1 to 100. |

**Output** (HTTP 200)

| Field | Type | Notes |
|---|---|---|
| `lead_id` | string | Echo. |
| `points` | array | Empty when the lead has no record. |
| `points[].qualified_at` | ISO 8601 timestamp | Sort key, newest first. |
| `points[].bant_score` | number | |
| `points[].win_probability` | number | |
| `points[].suggested_next_step` | string | |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `lead_id` is empty or too long, or `last_n` is not an integer from 1 to 100. | Fix the value. |
| `SALES_LEAD_QUALIFICATION_AGENT_READ_FAILED` | 502 | The read failed. | Call again. |

**Example**: `snippets/illustrative/read-score-history.sh`, `snippets/illustrative/read-score-history.sh`.

### `DELETE /leads/{lead_id}/qualifications`

Deletes every qualification of one lead.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_ADMIN` |
| Idempotent | yes. A second call deletes 0. |
| Limits | 100 records read and deleted per round, 50 rounds (5,000 records) per call |

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `lead_id` | string (path) | yes | | 1 to 128 characters. |

**Output** (HTTP 200)

| Field | Type | Notes |
|---|---|---|
| `lead_id` | string | Echo. |
| `deleted` | integer | Records deleted in this call. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `lead_id` is empty or too long. | Send a valid id. |
| `SALES_LEAD_QUALIFICATION_AGENT_ERASE_QUEUED` | 409 | A project approval policy queued a delete. The erasure is not complete. | Approve the queued change or lift the policy, then call again. |
| `SALES_LEAD_QUALIFICATION_AGENT_ERASE_FAILED` | 502 | A read or delete failed, or the lead has more than 5,000 records. | Call again; deleted records stay deleted. |

**Example**: `snippets/illustrative/erase-a-lead.sh`, `snippets/illustrative/erase-a-lead.sh`.

### `POST /erasure`

The subject-erasure hook. The platform calls it when a subject is erased; an operator cannot call it, and it has no operator role. The manifest declares it as the extension's `erasure_hook`, and the `lead_qualifications` entry in `personal_data` is `external`: its `lead_id` column holds the id the caller sent, not an email or a platform user id, so the platform cannot match it to a subject on its own.

| | |
|---|---|
| Called by | the platform's erasure process |
| Needs | no operator role |
| Idempotent | yes. A second call deletes 0 and answers `not_found: 1`. |

**Input** (JSON body)

| Field | Type | Required | Notes |
|---|---|---|---|
| `deliveryId` | string | yes | 1 to 128 characters. Stable across retries of one call. |
| `erasureId` | string | yes | 1 to 128 characters. |
| `subjectId` | string | yes | 1 to 128 characters. The platform's opaque id for the subject. |

**What it does.** It deletes every record whose `lead_id` equals `subjectId`. That matches only when the caller used the platform's subject id as the `lead_id`. Rows keyed by the caller's own `lead_id` do not match the subject and are not touched; an answer of `not_found: 1` means no record matched. Erase those rows with `DELETE /leads/{lead_id}/qualifications`.

**Output** (HTTP 200)

| Field | Type | Notes |
|---|---|---|
| `status` | string | `done`, or `retry` when a project approval policy queued a delete. |
| `outcome.deleted` | integer | Records deleted. |
| `outcome.not_found` | integer | `1` only when no record matched the subject. |
| `retry_after` | integer | With `retry`: 3600 seconds. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A body field is missing or out of range. | The platform sends a valid body; check the call. |
| `SALES_LEAD_QUALIFICATION_AGENT_ERASE_FAILED` | 502 | A read or delete failed. | The platform calls again. |

## 3. Tables

### `lead_qualifications`

A documents collection in the project. It holds only the agent's own score for each lead. The extension writes to it directly, with a write grant on this one collection and no other, and declares no schema or index for it.

| | |
|---|---|
| Written by | the extension, directly (`POST /leads/qualify`, `POST /leads/batch-qualify`; `documents write`) |
| Read by | the extension (`documents read`); anything else you grant |
| Deleted by | `DELETE /leads/{lead_id}/qualifications` and `POST /erasure` (`documents delete`) |
| Retention | none set by the extension |
| Largest read | 1,000 records per read of the score history; 1 for a single qualification |

| Field | Type | Null | Default | Meaning |
|---|---|---|---|---|
| `qualification_id` | string | no | | UUID of the run. |
| `lead_id` | string | no | | The `lead_id` sent. |
| `bant_score` | integer | no | | 0 to 100. |
| `win_probability` | number | no | | 0 to 1. |
| `suggested_next_step` | string | no | | One of the five next steps. |
| `qualification_reasoning` | string | no | | At most 280 characters. |
| `qualification_model` | string | no | | `phi-3-mini` or `mistral-7b`. |
| `qualification_at` | ISO 8601 timestamp | no | | When the qualification was made. |

## 4. Settings

Three install settings, all protected (a change needs a fresh step-up). The extension has no feature flag. A qualification, single or batch, reads them again on every request with the plugin token, and none is taken from a request body.

| Key | Type | Default | Range | Meaning |
|---|---|---|---|---|
| `inference_models_allowlist` | list | `["phi-3-mini"]` | `phi-3-mini`, `mistral-7b`; at most 2, no repeats | The models a qualification may call. An empty list refuses qualification. |
| `default_inference_model` | enum | `phi-3-mini` | `phi-3-mini` or `mistral-7b` | The one model every qualification uses. It must be in `inference_models_allowlist`, or qualification is refused. |
| `audit_inference_execution_enabled` | boolean | `false` | | The switch for the audit of model calls. When on, each model call tries to emit one audit event. |

A read that fails, or a value that is not of its declared shape (not a list of listed values without repeats, not one of the two models, not a boolean), answers 503 `SALES_LEAD_QUALIFICATION_AGENT_SETTINGS_UNAVAILABLE`; a default model outside the allowed models, or an empty allowlist, answers 409 `SALES_LEAD_QUALIFICATION_AGENT_SETTING_REFUSES_QUALIFICATION`. In both cases nothing is sent to the model, and the agent never falls back to another model.

How a lead is scored is set by the request fields. The instructions sent to the model are fixed in the extension.

## 5. Events the extension writes

The agent emits no audit event of its own today and sends no notifications. When `audit_inference_execution_enabled` is on, each model call tries to emit `extension.sales-lead-qualification-agent.inference_executed` (the model, the outcome `ok`, `parse_failed` or `inference_failed`, and `tokens_used`; never a lead, a contact or text). The platform does not accept extension audit events yet, so the emit is best effort: no event is written until the platform accepts them, a refused emit never changes a qualification, and the answer then says `audit: failed`.

## 6. Errors

All errors use the envelope `{ "ok": false, "error": string, "code": string }`. `error` is a fixed message, except `K9O_VALIDATION_ERROR`, whose message names the field, and the batch variants, which start `leads[<index>]:`. No error carries a `reason`. `COLLECTION_MISSING` adds a `collection` field naming the missing collection.

| Code | Status | Condition | A retry can succeed |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A body, path or query value breaks a rule in section 2. | After you fix it. |
| `SALES_LEAD_QUALIFICATION_AGENT_EMAIL_MISSING` | 422 | `contact_email` is absent, null or empty. | After you fix it. |
| `SALES_LEAD_QUALIFICATION_AGENT_MODEL_OUTPUT_INVALID` | 422 | The model's answer failed validation. | Yes, the model may answer differently. |
| `SALES_LEAD_QUALIFICATION_AGENT_SETTINGS_UNAVAILABLE` | 503 | The install settings could not be read or one is not valid; nothing was sent to the model. | Yes. |
| `SALES_LEAD_QUALIFICATION_AGENT_SETTING_REFUSES_QUALIFICATION` | 409 | The default model is not in the allowed models; nothing was sent to the model. | After the setting is corrected. |
| `SALES_LEAD_QUALIFICATION_AGENT_QUALIFICATION_NOT_FOUND` | 404 | No qualification has the id. | After you fix the id. |
| `SALES_LEAD_QUALIFICATION_AGENT_INFERENCE_FAILED` | 502 | The model call failed. | Yes. |
| `SALES_LEAD_QUALIFICATION_AGENT_WRITE_FAILED` | 502 | The write failed and the record was not stored. | Yes, once the cause is fixed. |
| `SALES_LEAD_QUALIFICATION_AGENT_READ_FAILED` | 502 | A collection read failed. | Yes. |
| `SALES_LEAD_QUALIFICATION_AGENT_ERASE_QUEUED` | 409 | A delete was queued for approval and not applied. | After the queued change is approved or the policy is lifted. |
| `SALES_LEAD_QUALIFICATION_AGENT_ERASE_FAILED` | 502 | A read or delete failed, or the lead has more than 5,000 records. | Yes. |
| `COLLECTION_MISSING` | 409 | The `lead_qualifications` collection does not exist in the project. The body also carries `collection` with its name. Any route can answer it. | After an operator creates the collection (Console, Data > Collections). |
