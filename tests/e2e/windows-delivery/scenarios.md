# Scenario Catalog

## Supported Lanes

| Scenario ID | Target Lane | Scenario | Expected Visible Status | Key Checks | NFR Trace |
| --- | --- | --- | --- | --- | --- |
| `WD-S01` | `WD-T01` to `WD-T04` | Ordinary text field accepts direct Unicode delivery | Supported | Text lands at focus, no false fallback copy, latency captured | `NFR2`, `NFR3` |
| `WD-S02` | `WD-T01` to `WD-T04` | Standard sample set across supported apps | Supported | Chinese, English, mixed text, punctuation, emoji, newline, and long text behave as expected | `NFR3`, `NFR4` |
| `WD-S03` | `WD-T05` | Named IM input box on tested app/version | Supported or degraded | Record exact app/version and keep claim limited to that evidence | `NFR4`, `NFR19` |

## Degraded Recovery Lanes

| Scenario ID | Target Lane | Scenario | Expected Visible Status | Key Checks | NFR Trace |
| --- | --- | --- | --- | --- | --- |
| `WD-D01` | `WD-R01` | Injection is blocked but clipboard fallback succeeds | Degraded | Result is not mislabeled as direct success, next action stays explicit | `NFR13`, `NFR15`, `NFR16` |
| `WD-D02` | `WD-R02` | Operator forces clipboard-only mode | Degraded | Manual paste expectation is visible and clipboard path stays recoverable | `NFR13`, `NFR16` |
| `WD-D03` | `WD-R03` | Network interruption during trusted session reuse | Degraded | Reconnect and recovery messaging stay honest, no silent success | `NFR13`, `NFR17` |

## Unsupported or Limited Lanes

| Scenario ID | Target Lane | Scenario | Expected Visible Status | Key Checks | NFR Trace |
| --- | --- | --- | --- | --- | --- |
| `WD-U01` | `WD-U01` | Elevated window rejects direct delivery | Unsupported direct delivery | Existing input is not deleted, fallback or next action is explicit | `NFR14`, `NFR15`, `NFR19` |
| `WD-U02` | `WD-U02` | Game, anti-cheat, or custom-rendered target | Unsupported or limited | Do not claim stability; record exact limitation and visible guidance | `NFR19`, `NFR21` |

## Reliability Sweep

| Scenario ID | Target Lane | Scenario | Expected Visible Status | Key Checks | NFR Trace |
| --- | --- | --- | --- | --- | --- |
| `WD-Q01` | `WD-T01` or `WD-T02` | 50-send stability run | Supported or degraded | No crash, no duplicate injection on replay, repeated failure remains visible | `NFR12`, `NFR17` |

## Classification Rule

- Use `Supported` only when the scenario meets the current public promise line with current evidence.
- Use `Degraded` when recovery works through clipboard fallback, clipboard-only, or another explicitly surfaced recovery path.
- Use `Unsupported` when the context is outside the public MVP promise or the result cannot be made trustworthy enough for release claims.
