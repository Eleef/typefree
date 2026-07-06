# Windows MVP Target Matrix

## Release Targets

| Lane ID | Platform | Target | Expected Class | Release Weight | Evidence Rule |
| --- | --- | --- | --- | --- | --- |
| `WD-T01` | Windows 11 | Notepad | Supported | Must pass | Record direct delivery success rate and latency on the standard sample set. |
| `WD-T02` | Windows 11 | Chrome or Edge text input | Supported | Must pass | Record direct delivery success rate and any clipboard fallback evidence. |
| `WD-T03` | Windows 11 | Word or WPS editor | Supported | Must pass | Record direct delivery success rate and long-text behavior. |
| `WD-T04` | Windows 11 | VS Code editor | Supported | Must pass | Record direct delivery success rate and mixed-language behavior. |
| `WD-T05` | Windows 11 | One IM input box from WeChat, QQ, or DingTalk | Evidence-gated | Must review | Do not make a public IM claim until one named app and version has current evidence. |
| `WD-T06` | Windows 10 | Same target set as `WD-T01` to `WD-T04` | Suggested validation | Should run | Use failures as regression signals, not automatic scope expansion. |

## Recovery and Limitation Lanes

| Lane ID | Platform | Target | Expected Class | Release Weight | Evidence Rule |
| --- | --- | --- | --- | --- | --- |
| `WD-R01` | Windows 11 | Clipboard fallback after blocked injection | Degraded | Must review | Prove the UI reports fallback honestly and preserves recovery actions. |
| `WD-R02` | Windows 11 | Clipboard-only mode | Degraded | Must review | Confirm the shell remains explicit about manual paste expectations. |
| `WD-R03` | Windows 11 | Network drop and reconnect | Degraded | Must review | Capture reconnect visibility and whether confirmed text remains recoverable. |
| `WD-U01` | Windows 11 | Elevated or administrator window | Unsupported direct delivery | Must review | Evidence should confirm fallback or explicit limitation messaging, not silent failure. |
| `WD-U02` | Windows 11 | Game, anti-cheat, or custom-rendered target | Unsupported or limited | Must review | Record the limitation clearly; do not convert this lane into a support promise. |

## Traceability

| Promise Line | Backing Evidence |
| --- | --- |
| Windows 11 is the must-pass MVP target | `WD-T01` to `WD-T05` |
| Windows 10 is validation-only | `WD-T06` |
| Clipboard fallback is a degraded recovery path, not full equivalence | `WD-R01`, `WD-R02` |
| Elevated and special rendering targets are not promised as stable direct-delivery contexts | `WD-U01`, `WD-U02` |

## Standard Sample Set

- Short Chinese sentence
- Short English sentence
- Mixed Chinese and English sentence
- Sentence with punctuation
- Sentence containing emoji
- Two-paragraph newline sample
- Long text near 1000 characters
