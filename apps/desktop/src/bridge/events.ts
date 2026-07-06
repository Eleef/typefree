import type { EventBaseline } from "../shared/models/status";

const bootstrapEvents = [
  "session.state_changed",
  "pairing.requested",
  "delivery.result_ready",
  "diagnostics.export_ready",
] as const;

export function listEventBaselines(): readonly EventBaseline[] {
  return bootstrapEvents.map((name) => ({
    name,
    source: "bootstrap",
  }));
}
