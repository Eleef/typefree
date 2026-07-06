# Evidence Template

Copy this template for each validation run or release-candidate check.

## Run Header

| Field | Value |
| --- | --- |
| Run date | |
| Reviewer | |
| Desktop build | |
| Mobile build | |
| Windows version | |
| Target app and version | |
| Window or target class | |
| Delivery mode | |
| Scenario id | |
| Target lane | |
| Expected outcome class | |

## Result Record

| Field | Value |
| --- | --- |
| Observed outcome class (`supported` / `degraded` / `unsupported`) | |
| User-visible status label | |
| Success method (`unicode` / `clipboard_paste` / `clipboard_only` / `none`) | |
| Error code name | |
| Recovery action shown to user | |
| Latency summary | |
| Success count / total | |
| Fallback count / total | |
| Crash or restart observed | |
| Duplicate delivery observed | |
| Diagnostics export or enhanced mode needed | |
| Evidence reference (screenshot, log bundle, issue id) | |

## Acceptance Notes

- What matched the expected behavior:
- What degraded or failed:
- Whether the current support claim remains valid:
- Follow-up issue or backlog item:

## Privacy Rule

- Do not paste raw transcript text into this file.
- If text shape matters, describe it by category only, such as `mixed language`, `emoji sample`, or `long text`.

## Release Decision

| Decision | Value |
| --- | --- |
| Keep current support claim | `yes / no` |
| Restrict claim to degraded path | `yes / no` |
| Mark as unsupported until revalidated | `yes / no` |
| Escalate to diagnostics/export evidence review | `yes / no` |
