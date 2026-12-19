import fs from "node:fs";

function readContract(name) {
  return JSON.parse(fs.readFileSync(new URL(`./contract/${name}.json`, import.meta.url), "utf8"));
}

const screens = readContract("screens");
const fields = readContract("fields");
const anchors = readContract("anchors");
const owns = Object.hasOwn;

export function validateContent(tutorial, tables) {
  const sections = tables.protocols.flatMap(({ sections }) => sections);
  const steps = sections.flatMap(({ steps }) => steps);
  const records = { ...tables, sections, steps };
  const ids = new Map(Object.entries(records).map(([entity, rows]) => [
    entity,
    new Set(rows.map((row) => entity === "storage_objects" || entity === "instruments"
      ? row.sourceServerId : row.id))
  ]));

  for (const step of tutorial.steps) {
    const fail = (reason) => {
      throw new Error(`Tutorial ${tutorial.id} step ${step.id}: ${reason}`);
    };
    const requireReference = (entity, value) => {
      if (typeof value !== "string" || !ids.get(entity)?.has(value.toLowerCase())) {
        fail(`unknown ${entity} reference ${JSON.stringify(value)}`);
      }
    };
    const requireValue = (type, value) => {
      if (["string", "boolean", "number"].includes(type)) {
        if (typeof value !== type) fail(`expected ${type}, got ${JSON.stringify(value)}`);
      } else {
        requireReference(type, value);
      }
    };

    const overrides = step.anchorOverrides ?? {};
    if (typeof overrides !== "object" || Array.isArray(overrides)) fail("invalid anchorOverrides");
    for (const platform of Object.keys(overrides)) {
      if (!owns(anchors, platform)) fail(`unknown anchor platform ${platform}`);
      if (typeof overrides[platform] !== "string") fail(`invalid ${platform} anchor override`);
    }
    const bodyOverrides = step.bodyOverrides ?? {};
    if (typeof bodyOverrides !== "object" || Array.isArray(bodyOverrides)) fail("invalid bodyOverrides");
    for (const platform of Object.keys(bodyOverrides)) {
      if (!owns(anchors, platform)) fail(`unknown body platform ${platform}`);
      if (typeof bodyOverrides[platform] !== "string" || !bodyOverrides[platform].trim()) {
        fail(`invalid ${platform} body override`);
      }
    }
    for (const [platform, declarations] of Object.entries(anchors)) {
      const anchor = overrides[platform] ?? step.anchor;
      if (anchor === undefined || anchor === null) continue;
      if (typeof anchor !== "string") fail(`invalid ${platform} anchor`);
      if (owns(declarations, anchor) && declarations[anchor] === null) continue;
      const pattern = Object.keys(declarations).find((name) =>
        declarations[name] && anchor.startsWith(name.split("{")[0])
      );
      if (!pattern) fail(`unknown ${platform} anchor ${anchor}`);
      requireReference(declarations[pattern], anchor.slice(pattern.indexOf("{")));
    }

    const condition = step.completion;
    if (condition.kind === "manual") continue;
    if (condition.kind === "screenVisible") {
      const screen = condition.screen;
      if (typeof screen !== "string") fail("screen must be a string");
      const [name, id, extra] = screen.split(":");
      if (!owns(screens, name) || extra !== undefined) fail(`unknown screen ${screen}`);
      if (screens[name]) requireReference(screens[name], id);
      else if (id !== undefined) fail(`screen ${name} does not take an ID`);
      continue;
    }

    const entity = condition.entity;
    if (!owns(fields, entity)) fail(`unknown entity ${entity}`);
    const fieldType = (field) => {
      if (!owns(fields[entity], field)) fail(`unknown field ${entity}.${field}`);
      return fields[entity][field];
    };
    if (condition.kind === "fieldEquals") {
      requireReference(entity, condition.id);
      const type = fieldType(condition.field);
      if (Array.isArray(type)) fail(`equals is unsupported for ${condition.field}`);
      requireValue(type, condition.value);
      continue;
    }
    if (condition.kind === "recordCount" && (!Number.isSafeInteger(condition.delta) || condition.delta < 1)) {
      fail("recordCount delta must be a positive integer");
    }
    const where = condition.where ?? {};
    if (typeof where !== "object" || Array.isArray(where)) fail("where must be an object");
    for (const [field, predicate] of Object.entries(where)) {
      const type = fieldType(field);
      if (!predicate || typeof predicate !== "object" || Object.keys(predicate).length !== 1) {
        fail(`expected one predicate operator for ${field}`);
      }
      const [[operator, value]] = Object.entries(predicate);
      if (operator === "notNull") requireValue("boolean", value);
      else if (operator === "contains" && Array.isArray(type)) requireValue(type[0], value);
      else if (operator === "equals" && !Array.isArray(type)) requireValue(type, value);
      else fail(`unsupported predicate ${operator} for ${field}`);
    }
  }
}
