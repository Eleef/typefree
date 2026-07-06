# Windows Delivery Validation Pack

## Purpose

This folder holds the release-evidence pack for the Windows-first MVP. A public trial is not considered ready until the must-pass Windows lanes have current evidence recorded here.

## Files

- `targets.md`: release target matrix and promise line
- `scenarios.md`: supported, degraded, and unsupported validation scenarios
- `evidence-template.md`: repeatable evidence sheet and summary rollup

## Usage

1. Read `targets.md` and choose the lane to validate.
2. Read `scenarios.md` and map the run to a scenario id.
3. Copy the template from `evidence-template.md` into the run notes for that execution window.
4. Record the observed result as `supported`, `degraded`, or `unsupported`.
5. Update the support matrix only after evidence exists for the claim.

## Recording Rules

- Do not store raw transcript text in this pack.
- Record build identifiers for desktop and mobile on every run.
- Record the OS lane, target app/version, and window or target class on every run.
- Record the visible delivery outcome, recovery path, and error code name when present.
- Record both the expected outcome class and the observed outcome class.
- Record whether diagnostics export or enhanced diagnostics mode was needed to explain the result.
- If a lane is not rerun for the current release window, do not keep claiming it from stale evidence.
- Unsupported or inconsistent results stay visible as limitations; they do not silently become supported.

## Release Gate

- Windows 11 must-pass lanes require current evidence before MVP release review.
- Windows 10 is a suggested validation lane used to catch regressions early without expanding the public promise line.
- At least one IM target must be explicitly evidenced before any IM support claim is repeated externally.
