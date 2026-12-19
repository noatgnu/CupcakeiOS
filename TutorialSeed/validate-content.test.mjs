import assert from "node:assert/strict";
import test from "node:test";
import { validateContent } from "./validate-content.mjs";

const protocolId = "11111111-0000-4000-8000-000000000001";
const tables = { protocols: [{ id: protocolId, sections: [] }], sessions: [{ id: "session" }] };

function tutorial(completion, options = {}) {
  return { id: "fixture", steps: [{ id: "check", completion, ...options }] };
}

const cases = [
  ["unknown screen", { kind: "screenVisible", screen: "unknown" }],
  ["unknown protocols reference", { kind: "screenVisible", screen: "protocolDetail:missing" }],
  ["unknown entity", { kind: "recordExists", entity: "unknown" }],
  ["unknown field", { kind: "recordExists", entity: "sessions", where: { unknown: { equals: true } } }],
  ["unknown protocols reference", {
    kind: "recordExists", entity: "sessions", where: { protocolIds: { contains: "missing" } }
  }],
  ["unknown sessions reference", {
    kind: "fieldEquals", entity: "sessions", id: "missing", field: "enabled", value: true
  }],
  ["expected boolean", { kind: "recordExists", entity: "sessions", where: { enabled: { equals: "true" } } }],
  ["unsupported predicate", {
    kind: "recordExists", entity: "sessions", where: { enabled: { contains: "true" } }
  }],
  ["recordCount delta", { kind: "recordCount", entity: "sessions", delta: 0 }],
  ["unknown anchor platform", { kind: "manual" }, { anchorOverrides: { desktop: "tab.protocols" } }],
  ["unknown body platform", { kind: "manual" }, { bodyOverrides: { desktop: "Click it." } }],
  ["invalid android body override", { kind: "manual" }, { bodyOverrides: { android: "" } }],
  ["unknown android anchor", { kind: "manual" }, { anchor: "tab.inventory" }],
  ["unknown protocols reference", { kind: "manual" }, { anchor: "protocol.row.missing" }]
];

for (const [index, [message, completion, options]] of cases.entries()) {
  test(`invalid fixture ${index + 1} reports ${message}`, () => {
    assert.throws(() => validateContent(tutorial(completion, options), tables),
      new RegExp(`Tutorial fixture step check: ${message}`));
  });
}

test("checks typed references while accepting ordinary ID-shaped strings", () => {
  validateContent(tutorial({
    kind: "fieldEquals", entity: "sessions", id: "session", field: "name", value: protocolId
  }, { anchor: `protocol.row.${protocolId}` }), tables);
});
