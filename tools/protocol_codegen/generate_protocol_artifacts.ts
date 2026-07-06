export function generateProtocolArtifacts(): string {
  return "Protocol code generation is intentionally deferred until Story 1.2 freezes the contract.";
}

if (import.meta.url === `file://${process.argv[1]}`) {
  console.log(generateProtocolArtifacts());
}
