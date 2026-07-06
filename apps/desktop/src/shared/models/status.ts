export interface CommandBaseline {
  readonly name: string;
  readonly status: "placeholder" | "implemented";
}

export interface EventBaseline {
  readonly name: string;
  readonly source: "bootstrap";
}
