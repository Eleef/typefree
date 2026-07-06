# Diagnostics Guide

## What diagnostics exist

1. **Recent result summaries:** The desktop companion keeps a bounded recent history of delivery outcomes, including status, processing path, error family, and next-step guidance.
2. **Redacted desktop logs:** The helper writes structured JSONL diagnostics with privacy-safe metadata. These logs do not contain raw audio, full tokens, private keys, or raw text bodies.
3. **Diagnostics export bundle:** When the user explicitly triggers export, the desktop helper packages recent summaries, approved environment data, and redacted logs into a privacy-safe support bundle.
4. **Temporary enhanced diagnostics:** Users can temporarily enable deeper diagnostics capture for a limited window, after which it auto-disables.

## When to share information

- **User consent:** Diagnostics exports must only be sent to support when the user explicitly requests help; the UI prevents accidental uploads.
- **Scope of support:** Diagnostic data is used for the Windows desktop companion and Android pairing; no server-side speech processing, iOS, macOS, or Linux components are involved.
- **Privacy default:** The export bundle is designed to stay user-safe by default, so support receives classified failures and environment context without raw text payloads.

## Troubleshooting steps

1. **Validate network:** Ensure the Android phone and Windows machine are on the same private LAN, and the desktop helper can accept the local `WSS` connection.
2. **Re-run the flow:** Confirm text on the Android device, watch for connection or delivery errors, and check whether the Windows helper reports direct delivery, clipboard fallback, limited target, or failure.
3. **Review support boundaries:** If the active target is an elevated window, game, anti-cheat surface, or custom-rendered control, move to an ordinary Windows text field first.
4. **Collect diagnostics:** Trigger the diagnostics export after reproducing the issue, then store the sanitized bundle for support review.

## Known limitations

- **Windows coverage only:** No diagnostics exist for other operating systems or WebRTC sessions.
- **Manual diagnostics:** Automatic background exports are not implemented; users must manually trigger diagnostics export when support needs it.
- **Boundary-limited targets:** Diagnostics can describe limited or failed delivery, but they do not turn unsupported administrator/game/custom-control targets into supported ones.
