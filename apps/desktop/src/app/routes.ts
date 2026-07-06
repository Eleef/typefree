export const desktopRoutes = [
  "tray-panel",
  "pairing-page",
  "settings-page",
  "diagnostics-page",
] as const;

export type DesktopRoute = (typeof desktopRoutes)[number];
