# Support Matrix

Typefree public support claims for this MVP are intentionally narrow and Windows-first. This document is the outward-facing claim line, and `tests/e2e/windows-delivery/` is the release-evidence pack that must back each claim with current run data.

## Validation baseline

- **Must-pass:** Windows 11 desktop paired with the Android companion on the same private LAN.
- **Suggested validation:** Windows 10 desktop. This is a regression-check tier, not an expanded promise line.
- **Evidence refresh rule:** A claim stays public only while the matching `WD-*` lane has current release-window evidence.

## Claim Matrix

| Scope | Classification | Backing lanes | Notes |
| --- | --- | --- | --- |
| Android companion on the same private LAN as the Windows host | Supported | `WD-T01` to `WD-T05` | This is the only shipped mobile companion path in the MVP. |
| Windows 11 ordinary user-level text fields in Notepad, Chrome or Edge editable fields, Word or WPS, and VS Code | Supported | `WD-T01` to `WD-T04`, `WD-S01`, `WD-S02`, `WD-Q01` | These lanes define the must-pass Windows baseline and carry the success-rate and latency evidence. |
| One named IM input box on a tested WeChat, QQ, or DingTalk version | Evidence-gated | `WD-T05`, `WD-S03` | No general IM promise should be made until one exact app and version has current evidence. |
| Windows 10 regression lane for the same ordinary text targets | Suggested validation only | `WD-T06` | This lane helps catch regressions but does not expand the public support boundary. |
| Clipboard fallback after blocked Unicode injection | Degraded recovery | `WD-R01`, `WD-D01` | Recovery is explicit and user-visible; it is not equivalent to direct supported delivery. |
| Clipboard-only mode | Degraded recovery | `WD-R02`, `WD-D02` | Manual paste or refocus may still be required even when transport remains healthy. |
| Network interruption during a trusted session | Degraded recovery | `WD-R03`, `WD-D03` | Evidence should confirm honest reconnect or recovery guidance rather than silent success. |
| Administrator or other elevated windows | Unsupported direct delivery | `WD-U01` | Validation exists to prove the limitation remains explicit, not to turn this into a support promise. |
| Games, anti-cheat surfaces, and some custom-rendered or self-drawn controls | Unsupported or limited | `WD-U02` | Exact limitations should stay visible in evidence and product wording. |

## Out-of-Scope Boundaries

- **Platform boundary:** iOS, macOS, Linux, and WebRTC/browser clients.
- **Feature boundary:** Offline ASR, automatic update flows, and any non-LAN operation outside the Android-to-Windows MVP path.
- **Claim boundary:** Unsupported or degraded evidence must remain visible and must not be silently relabeled as supported.

## Evidence Handling

- Record build ids, target app/version, visible outcome class, latency, fallback use, and error code names against the validation-pack template.
- Do not store raw transcript content in the validation pack; use sample categories or sample-set identifiers instead.
- If a lane is not rerun for the current release window, remove or narrow the corresponding public claim until fresh evidence exists.
