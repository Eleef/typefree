import { readFile } from "node:fs/promises";
import { resolve } from "node:path";

const schemaPath = resolve("schemas", "protocol-v1.schema.json");
const fixtureDir = resolve("tests", "fixtures", "protocol");
const raw = await readFile(schemaPath, "utf8");
const schema = JSON.parse(raw);

const failures = [];

const expectedMessageRefs = [
  "#/$defs/PairRequestMessage",
  "#/$defs/PairAcceptMessage",
  "#/$defs/HelloMessage",
  "#/$defs/HelloAckMessage",
  "#/$defs/InsertTextMessage",
  "#/$defs/AckMessage",
  "#/$defs/ErrorMessage",
];

const expectedErrorCodes = [
  1001, 1002, 1003, 1004, 1005,
  2001, 2002, 2003,
  3001, 3002, 3003, 3004,
  4001, 4002, 4003,
  5001,
];

const expectedFixtures = [
  "pair_request.json",
  "pair_accept.json",
  "qr-payload.json",
  "hello.json",
  "hello_ack.json",
  "insert_text.json",
  "ack.json",
  "error-seq-mismatch.json",
];

if (schema.$schema !== "https://json-schema.org/draft/2020-12/schema") {
  failures.push("schema draft must be JSON Schema 2020-12");
}

if (typeof schema.$id !== "string" || schema.$id.length === 0) {
  failures.push("schema must declare a non-empty $id");
}

if (!Array.isArray(schema.oneOf) || schema.oneOf.length !== expectedMessageRefs.length) {
  failures.push("schema must expose the full frozen message set via oneOf");
}

const actualRefs = Array.isArray(schema.oneOf)
  ? schema.oneOf.map((entry) => entry?.$ref)
  : [];
for (const ref of expectedMessageRefs) {
  if (!actualRefs.includes(ref)) {
    failures.push(`schema missing message ref ${ref}`);
  }
}

if (!schema.$defs || typeof schema.$defs !== "object") {
  failures.push("schema must contain $defs");
}

const defs = schema.$defs ?? {};
for (const requiredDef of [
  "QrPayload",
  "MessageType",
  "Capability",
  "ErrorCode",
  "MessageBase",
]) {
  if (!defs[requiredDef]) {
    failures.push(`schema missing $defs.${requiredDef}`);
  }
}

const capabilityEnum = defs.Capability?.enum;
if (
  !Array.isArray(capabilityEnum) ||
  capabilityEnum.length !== 1 ||
  capabilityEnum[0] !== "insert_text"
) {
  failures.push("schema must freeze Capability enum to ['insert_text']");
}

const errorCodeEnum = defs.ErrorCode?.enum;
if (
  !Array.isArray(errorCodeEnum) ||
  JSON.stringify(errorCodeEnum) !== JSON.stringify(expectedErrorCodes)
) {
  failures.push("schema must freeze the stable ErrorCode enum");
}

const sigPattern = defs.base64_or_empty?.pattern;
if (sigPattern !== "^$|^[A-Za-z0-9+/_-]+={0,2}$") {
  failures.push("schema must keep sig as reserved base64/base64url-or-empty field");
}

for (const fixtureName of expectedFixtures) {
  const fixturePath = resolve(fixtureDir, fixtureName);
  let fixture;

  try {
    fixture = JSON.parse(await readFile(fixturePath, "utf8"));
  } catch (error) {
    failures.push(`fixture missing or invalid JSON: ${fixtureName} (${error.message})`);
    continue;
  }

  if (fixtureName === "qr-payload.json") {
    if (fixture.v !== 1 || !Array.isArray(fixture.cap) || fixture.cap[0] !== "insert_text") {
      failures.push(`fixture ${fixtureName} does not match the frozen QR contract baseline`);
    }
    continue;
  }

  if (fixture.v !== 1) {
    failures.push(`fixture ${fixtureName} must pin protocol version to 1`);
  }

  if (typeof fixture.type !== "string") {
    failures.push(`fixture ${fixtureName} must include a string type field`);
  }
}

if (failures.length > 0) {
  console.error("Schema validation failed:");
  for (const failure of failures) {
    console.error(`- ${failure}`);
  }
  process.exit(1);
}

console.log(`Schema OK: ${schemaPath}`);
