import fs from "node:fs";
import { validateContent } from "./validate-content.mjs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const SEED_DIR = path.dirname(fileURLToPath(import.meta.url));
const CUPCAKE_REPO = path.resolve(SEED_DIR, "..");
const FORMAT_REPO = path.resolve(
  process.env.CUPCAKE_PORTABLE_FORMAT ||
    path.join(os.homedir(), "Documents", "GitHub", "cupcake-portable-format")
);
const ANDROID_REPO = path.resolve(
  process.env.CUPCAKE_ANDROID_REPO ||
    path.join(os.homedir(), "AndroidStudioProjects", "CupcakeLIMS")
);

const PASSPHRASE = "cupcake-tutorial-seed-v1";
const SEED_TIMESTAMP_MS = 1765632000000;
const PROTOCOL_ID = "11111111-0000-4000-8000-000000000001";
const SESSION_ID = "33333333-0000-4000-8000-000000000001";
const PROJECT_ID = "44444444-0000-4000-8000-000000000001";
const JOB_ID = "55555555-0000-4000-8000-000000000001";
const METADATA_TABLE_ID = "66666666-0000-4000-8000-000000000001";
const METADATA_TABLE_SERVER_ID = "900000201";
const METADATA_TABLE_NAME = "Rab10 QC Samples";
const KANAMYCIN_STORED_INDEX = 1;
const KANAMYCIN_BARCODE = "CUP-KAN-0001";
const TEXT_ANNOTATION_ID = "33333333-0001-4000-8000-000000000001";
const IMAGE_ANNOTATION_ID = "33333333-0001-4000-8000-000000000002";
const AUDIO_ANNOTATION_ID = "33333333-0001-4000-8000-000000000003";
const TIME_KEEPER_ID = "33333333-0002-4000-8000-000000000001";
const SAMPLE_ACTION_ID = "22222222-0003-4000-8000-000000000001";

const STORAGE_SERVER_ID_BASE = 900000001;
const INSTRUMENT_SERVER_ID_BASE = 900000101;

const ALLOWED_COMPLETION_KINDS = new Set([
  "screenVisible",
  "recordExists",
  "recordCount",
  "fieldEquals",
  "manual"
]);

function pad(value, width) {
  return String(value).padStart(width, "0");
}

function sectionUuid(sectionIndex) {
  return `11111111-0001-4000-8000-${pad(sectionIndex + 1, 12)}`;
}

function stepUuid(sectionIndex, stepIndex) {
  return `11111111-0002-4000-8000-000000${pad(sectionIndex + 1, 2)}00${pad(stepIndex + 1, 2)}`;
}

function reagentUuid(index) {
  return `22222222-0000-4000-8000-${pad(index + 1, 12)}`;
}

function storedReagentUuid(index) {
  return `22222222-0001-4000-8000-${pad(index + 1, 12)}`;
}

function stepReagentUuid(index) {
  return `22222222-0002-4000-8000-${pad(index + 1, 12)}`;
}

function encodeNdjson(rows) {
  return Buffer.from(rows.map((row) => JSON.stringify(row)).join("\n") + "\n", "utf8");
}

function validateTutorials(tutorialsDir) {
  const filenames = fs
    .readdirSync(tutorialsDir)
    .filter((name) => name.endsWith(".json") && name !== "order.json")
    .sort();
  if (filenames.length === 0) {
    throw new Error("No tutorial JSON files found in TutorialSeed/tutorials");
  }
  const order = JSON.parse(fs.readFileSync(path.join(tutorialsDir, "order.json"), "utf8"));
  const expected = new Set(filenames.map((name) => name.slice(0, -5)));
  if (!Array.isArray(order) || order.length !== expected.size ||
      new Set(order).size !== expected.size || order.some((id) => !expected.has(id))) {
    throw new Error("Tutorial order must list each tutorial file exactly once");
  }
  const topics = JSON.parse(fs.readFileSync(path.join(tutorialsDir, "..", "contract", "topics.json"), "utf8"));
  const finishedTopics = new Set();
  let currentTopic = null;
  const files = [];
  for (const id of order) {
    const name = `${id}.json`;
    const fullPath = path.join(tutorialsDir, name);
    const raw = fs.readFileSync(fullPath, "utf8");
    const parsed = JSON.parse(raw);
    if (id === "index" || id === "legacy-progress-v1") {
      throw new Error(`Tutorial id ${id} is reserved for catalog metadata`);
    }
    if (parsed.id !== id || !/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(id)) {
      throw new Error(`Tutorial ${name} must have an id matching its filename`);
    }
    if (!Number.isSafeInteger(parsed.version) || parsed.version < 1) {
      throw new Error(`Tutorial ${name} unsupported version ${parsed.version}`);
    }
    if (typeof parsed.title !== "string" || typeof parsed.summary !== "string") {
      throw new Error(`Tutorial ${name} missing title or summary`);
    }
    if (!topics.includes(parsed.topic)) {
      throw new Error(`Tutorial ${name} has unknown topic ${JSON.stringify(parsed.topic)}`);
    }
    if (parsed.topic !== currentTopic) {
      if (finishedTopics.has(parsed.topic)) {
        throw new Error(`Tutorial ${name} must be listed next to the other ${parsed.topic} tutorials`);
      }
      if (currentTopic !== null) finishedTopics.add(currentTopic);
      currentTopic = parsed.topic;
    }
    if (!Number.isInteger(parsed.estimatedMinutes) || parsed.estimatedMinutes < 1) {
      throw new Error(`Tutorial ${name} invalid estimatedMinutes`);
    }
    if (!Array.isArray(parsed.steps) || parsed.steps.length === 0) {
      throw new Error(`Tutorial ${name} must have at least one step`);
    }
    const seenStepIds = new Set();
    for (const step of parsed.steps) {
      if (typeof step.id !== "string" || !step.id || seenStepIds.has(step.id)) {
        throw new Error(`Tutorial ${name} has invalid or duplicate step id ${step.id}`);
      }
      seenStepIds.add(step.id);
      if (typeof step.title !== "string" || typeof step.body !== "string") {
        throw new Error(`Tutorial ${name} step ${step.id} missing title or body`);
      }
      if (!step.completion || !ALLOWED_COMPLETION_KINDS.has(step.completion.kind)) {
        throw new Error(`Tutorial ${name} step ${step.id} has unknown completion kind`);
      }
    }
    files.push({ name, fullPath, raw });
  }
  return files;
}

async function importFormatLibs() {
  const libDir = path.join(FORMAT_REPO, "tools", "lib");
  const payload = await import(pathToFileURL(path.join(libDir, "payload.mjs")).href);
  const envelope = await import(pathToFileURL(path.join(libDir, "envelope.mjs")).href);
  const validator = await import(pathToFileURL(path.join(libDir, "notebook-validator.mjs")).href);
  return { payload, envelope, validator };
}

const REAGENT_MARKUP = /<cupcake-reagent name="([^"]+)"( scalable="true")?>(.*?)<span class="component-amount">([0-9]+(?:\.[0-9]+)?) ([^<]+)<\/span>(.*?)<\/cupcake-reagent>/g;

function buildTables(demo, templateSteps, deterministicUuidV3) {
  const storageObjects = demo.storageLocations.map((location, index) => {
    const serverId = String(STORAGE_SERVER_ID_BASE + index);
    return {
      id: deterministicUuidV3(`cupcake:portable:v1:storage-object:${serverId}`),
      sourceServerId: serverId,
      objectType: location.type,
      name: location.name,
      description: null,
      parentStorageObjectId: null,
      parentStorageObjectServerId: null,
      parentStorageObjectName: null,
      accessLabGroupServerIds: [],
      canDelete: false,
      ownerUsername: null,
      pngBase64: null,
      createdAtUnixMs: SEED_TIMESTAMP_MS,
      updatedAtUnixMs: SEED_TIMESTAMP_MS
    };
  });

  const instruments = demo.instruments.map((instrument, index) => {
    const serverId = String(INSTRUMENT_SERVER_ID_BASE + index);
    return {
      id: deterministicUuidV3(`cupcake:portable:v1:instrument:${serverId}`),
      sourceServerId: serverId,
      name: instrument.name,
      description: instrument.description,
      enabled: true,
      acceptsBookings: true,
      allowOverlappingBookings: false,
      maintenanceOverdue: false,
      metadataTableServerId: null,
      ownerServerId: null,
      ownerUsername: null,
      isVaulted: false,
      createdAtUnixMs: SEED_TIMESTAMP_MS,
      updatedAtUnixMs: SEED_TIMESTAMP_MS
    };
  });

  const reagents = demo.reagents.map((reagent, index) => ({
    id: reagentUuid(index),
    sourceServerId: null,
    name: reagent.name,
    unit: reagent.unit,
    createdAtUnixMs: SEED_TIMESTAMP_MS,
    updatedAtUnixMs: SEED_TIMESTAMP_MS
  }));

  const reagentIndexByKey = new Map();
  reagents.forEach((reagent, index) => {
    reagentIndexByKey.set(`${reagent.name.toLowerCase()}\0${reagent.unit.toLowerCase()}`, index);
  });

  const storedReagents = demo.reagents.map((reagent, index) => {
    const storage = storageObjects[index % storageObjects.length];
    const currentQuantity = index === 0 ? reagent.quantity - 50 : reagent.quantity;
    return {
      id: storedReagentUuid(index),
      sourceServerId: null,
      reagentId: reagentUuid(index),
      reagentServerId: null,
      reagentName: reagent.name,
      reagentUnit: reagent.unit,
      storageObjectId: storage.id,
      storageObjectServerId: storage.sourceServerId,
      storageObjectName: storage.name,
      quantity: reagent.quantity,
      currentQuantity,
      barcode: index === KANAMYCIN_STORED_INDEX ? KANAMYCIN_BARCODE : null,
      expirationDate: null,
      lowStockThreshold: null,
      molecularWeight: null,
      notes: null,
      shareable: false,
      accessAll: false,
      accessUserServerIds: [],
      accessLabGroupServerIds: [],
      notifyOnLowStock: false,
      pngBase64: null,
      metadataTableServerId: null,
      createdAtUnixMs: SEED_TIMESTAMP_MS,
      updatedAtUnixMs: SEED_TIMESTAMP_MS
    };
  });

  const reagentActions = [
    {
      id: SAMPLE_ACTION_ID,
      sourceServerId: null,
      storedReagentId: storedReagentUuid(0),
      actionType: "reserve",
      quantity: 50,
      notes: "Prepared overnight starter culture for Batch 12",
      sessionServerId: null,
      stepServerId: null,
      stepReagentServerId: null,
      createdAtUnixMs: SEED_TIMESTAMP_MS + 60000
    }
  ];

  const stepReagents = [];
  const stepIdsByPair = new Map();
  const sections = demo.sections.map((section, sectionIndex) => {
    const steps = section.steps.map((step, stepIndex) => {
      const id = stepUuid(sectionIndex, stepIndex);
      const pairKey = `${sectionIndex}:${stepIndex}`;
      stepIdsByPair.set(pairKey, id);
      const rawDescription = Object.hasOwn(templateSteps, pairKey)
        ? templateSteps[pairKey]
        : step.description;
      const compiledDescription = rawDescription.replace(
        REAGENT_MARKUP,
        (_full, name, scalableAttr, prefix, amount, unit, suffix) => {
          const quantity = Number(amount);
          if (!Number.isFinite(quantity)) {
            throw new Error(`Invalid reagent quantity ${amount} for ${name} at ${pairKey}`);
          }
          const scalable = Boolean(scalableAttr);
          const key = `${name.toLowerCase()}\0${unit.toLowerCase()}`;
          let reagentIndex = reagentIndexByKey.get(key);
          if (reagentIndex === undefined) {
            reagentIndex = reagents.length;
            reagents.push({
              id: reagentUuid(reagentIndex),
              sourceServerId: null,
              name,
              unit,
              createdAtUnixMs: SEED_TIMESTAMP_MS,
              updatedAtUnixMs: SEED_TIMESTAMP_MS
            });
            reagentIndexByKey.set(key, reagentIndex);
          }
          const stepReagentId = stepReagentUuid(stepReagents.length);
          stepReagents.push({
            id: stepReagentId,
            sourceServerId: null,
            stepId: id,
            reagentId: reagents[reagentIndex].id,
            quantity,
            scalable,
            scalableFactor: 1.0
          });
          let replacedSuffix = suffix;
          const lowerSuffix = suffix.toLowerCase();
          const lowerName = name.toLowerCase();
          const namePos = lowerSuffix.indexOf(lowerName);
          if (namePos !== -1) {
            replacedSuffix =
              suffix.slice(0, namePos) +
              `%${stepReagentId}.name%` +
              suffix.slice(namePos + name.length);
          }
          const quantityField = scalable ? "scaled_quantity" : "quantity";
          return `${prefix}%${stepReagentId}.${quantityField}% %${stepReagentId}.unit%${replacedSuffix}`;
        }
      );
      if (compiledDescription.includes("<cupcake-reagent")) {
        throw new Error(`Unparsed cupcake-reagent tag remaining in step ${pairKey}`);
      }
      return {
        id,
        sourceServerId: null,
        description: compiledDescription,
        order: stepIndex,
        durationSeconds: step.duration > 0 ? step.duration : null
      };
    });
    const timed = steps.map((s) => s.durationSeconds).filter((d) => d !== null);
    const totalDuration = timed.length > 0 ? timed.reduce((sum, d) => sum + d, 0) : null;
    return {
      id: sectionUuid(sectionIndex),
      sourceServerId: null,
      description: section.name,
      order: sectionIndex,
      durationSeconds: totalDuration,
      steps
    };
  });

  const protocols = [
    {
      id: PROTOCOL_ID,
      title: demo.protocolTitle,
      description: null,
      enabled: true,
      isLocallyAuthored: true,
      createdAtUnixMs: SEED_TIMESTAMP_MS,
      updatedAtUnixMs: SEED_TIMESTAMP_MS,
      source: {
        serverId: null,
        ownerServerId: null,
        editorServerIds: [],
        viewerServerIds: []
      },
      sections
    }
  ];

  const sessions = [
    {
      id: SESSION_ID,
      name: demo.sessionName,
      enabled: true,
      isRunning: true,
      isLocallyAuthored: true,
      status: "active",
      createdAtUnixMs: SEED_TIMESTAMP_MS + 120000,
      protocolIds: [PROTOCOL_ID],
      source: {
        serverId: null,
        uniqueId: null,
        protocolServerIds: [],
        projectServerIds: null,
        ownerServerId: null,
        editorServerIds: [],
        viewerServerIds: []
      }
    }
  ];

  const step00 = stepIdsByPair.get("0:0");
  const step01 = stepIdsByPair.get("0:1");

  const annotations = [
    {
      id: TEXT_ANNOTATION_ID,
      sourceServerId: null,
      sessionId: SESSION_ID,
      stepId: step00,
      annotationType: "text",
      text: "Inoculated 300 mL LB medium with 50 mg/L kanamycin from a single BL21(DE3) colony.",
      order: 0,
      scratched: false,
      createdAtUnixMs: SEED_TIMESTAMP_MS + 180000,
      transcription: null,
      language: null,
      translation: null,
      sourceInstrumentUsageId: null,
      attachment: null
    },
    {
      id: IMAGE_ANNOTATION_ID,
      sourceServerId: null,
      sessionId: SESSION_ID,
      stepId: step00,
      annotationType: "image",
      text: "Colony plate before inoculation",
      order: 1,
      scratched: false,
      createdAtUnixMs: SEED_TIMESTAMP_MS + 240000,
      transcription: null,
      language: null,
      translation: null,
      sourceInstrumentUsageId: null,
      attachment: {
        id: IMAGE_ANNOTATION_ID,
        origin: "pendingLocal",
        fileExtension: "png"
      }
    },
    {
      id: AUDIO_ANNOTATION_ID,
      sourceServerId: null,
      sessionId: SESSION_ID,
      stepId: step01,
      annotationType: "audio",
      text: "Incubation check note",
      order: 0,
      scratched: false,
      createdAtUnixMs: SEED_TIMESTAMP_MS + 300000,
      transcription: "Culture reached OD600 of 0.8 after four hours at 37 degrees Celsius.",
      language: "en",
      translation: null,
      sourceInstrumentUsageId: null,
      attachment: {
        id: AUDIO_ANNOTATION_ID,
        origin: "pendingLocal",
        fileExtension: "m4a"
      }
    }
  ];

  const timeKeepers = [
    {
      id: TIME_KEEPER_ID,
      sourceServerId: null,
      sessionId: SESSION_ID,
      stepId: step01,
      started: false,
      startTimeIso: "2026-12-13T12:05:00Z",
      currentDurationSeconds: 10800,
      originalDurationSeconds: 14400
    }
  ];

  const projects = [
    {
      id: PROJECT_ID,
      sourceServerId: null,
      name: demo.projectName,
      description: demo.projectDescription,
      createdAtUnixMs: SEED_TIMESTAMP_MS,
      updatedAtUnixMs: SEED_TIMESTAMP_MS
    }
  ];

  const instrumentJobs = [
    {
      id: JOB_ID,
      sourceServerId: null,
      jobName: demo.qcJobName,
      jobType: "analysis",
      status: "draft",
      projectId: PROJECT_ID,
      projectServerId: null,
      instrumentId: null,
      instrumentServerId: null,
      labGroupId: null,
      labGroupServerId: null,
      labGroupName: null,
      submittedAt: null,
      completedAt: null,
      metadataTableServerId: METADATA_TABLE_SERVER_ID,
      metadataTableName: METADATA_TABLE_NAME,
      staffServerIds: [],
      staffUsernames: [],
      canEditStaffOnlyColumns: false,
      funder: null,
      costCenter: null,
      ownerServerId: null,
      ownerUsername: null,
      isLocallyAuthored: true,
      createdAtUnixMs: SEED_TIMESTAMP_MS + 360000,
      updatedAtUnixMs: SEED_TIMESTAMP_MS + 360000
    }
  ];

  const metadataColumn = (position, name, type, value, ontologyType) => ({
    id: `66666666-0001-4000-8000-00000000000${position + 1}`,
    sourceServerId: null,
    localTempColumnId: String(-900000300 - position),
    name,
    displayName: null,
    type,
    columnPosition: position,
    value,
    notApplicable: false,
    notAvailable: false,
    mandatory: true,
    hidden: false,
    readonly: false,
    ontologyType,
    staffOnly: false,
    modifiers: []
  });
  const metadataTables = [
    {
      id: METADATA_TABLE_ID,
      sourceServerId: METADATA_TABLE_SERVER_ID,
      cacheKey: null,
      name: METADATA_TABLE_NAME,
      description: "Sample metadata for the Rab10 QC run.",
      sampleCount: 3,
      version: "1.0",
      ownerUsername: null,
      labGroupName: null,
      isPublished: false,
      canEdit: true,
      instrumentJobId: JOB_ID,
      sessionAnnotationId: null,
      columns: [
        metadataColumn(0, "source name", "special", "Rab10 QC", null),
        metadataColumn(1, "characteristics[organism]", "characteristics", null, "species"),
        metadataColumn(2, "characteristics[organism part]", "characteristics", "not applicable", "tissue"),
        metadataColumn(3, "assay name", "special", "run 1", null)
      ]
    }
  ];

  return {
    projects,
    storage_objects: storageObjects,
    reagents,
    stored_reagents: storedReagents,
    reagent_actions: reagentActions,
    instruments,
    instrument_jobs: instrumentJobs,
    metadata_tables: metadataTables,
    protocols,
    step_reagents: stepReagents,
    sessions,
    annotations,
    time_keepers: timeKeepers
  };
}

function buildPayloadBuffer(tables, payloadLib) {
  const recordsDir = path.join(SEED_DIR, "records");
  fs.mkdirSync(recordsDir, { recursive: true });

  const sources = [];
  for (const [tableName, rows] of Object.entries(tables)) {
    const encoded = encodeNdjson(rows);
    fs.writeFileSync(path.join(recordsDir, `${tableName}.ndjson`), encoded);
    sources.push({ kind: "records", identifier: tableName, data: encoded });
  }

  const attachmentsDir = path.join(SEED_DIR, "attachments");
  const attachmentSpecs = [
    { id: IMAGE_ANNOTATION_ID, filename: `${IMAGE_ANNOTATION_ID}.png` },
    { id: AUDIO_ANNOTATION_ID, filename: `${AUDIO_ANNOTATION_ID}.m4a` }
  ];
  let totalAttachmentBytes = 0;
  for (const spec of attachmentSpecs) {
    const data = fs.readFileSync(path.join(attachmentsDir, spec.filename));
    totalAttachmentBytes += data.length;
    sources.push({ kind: "attachment", identifier: spec.id, data });
  }
  if (totalAttachmentBytes >= 500 * 1024) {
    throw new Error(`Attachments exceed 500 KB budget: ${totalAttachmentBytes} bytes`);
  }

  const metadata = {
    platform: "apple",
    appVersion: "tutorial-seed-v1",
    schemaVersion: "1",
    excludedAttachments: []
  };
  return payloadLib.packPayload(metadata, sources);
}

function writeTargetBundle(targetDir, backupBuffer, tutorialFiles, index) {
  fs.mkdirSync(targetDir, { recursive: true });
  fs.writeFileSync(path.join(targetDir, "tutorial-seed-v1.cupcakebackup"), backupBuffer);
  const targetTutorialsDir = path.join(targetDir, "tutorials");
  fs.mkdirSync(targetTutorialsDir, { recursive: true });
  fs.writeFileSync(path.join(targetTutorialsDir, "index.json"), JSON.stringify(index, null, 2) + "\n");
  fs.copyFileSync(path.join(SEED_DIR, "source", "legacy-progress-v1.json"),
    path.join(targetTutorialsDir, "legacy-progress-v1.json"));
  for (const file of tutorialFiles) {
    fs.writeFileSync(path.join(targetTutorialsDir, file.name), file.raw, "utf8");
  }
}

function writeTestContract(targetDir) {
  fs.mkdirSync(targetDir, { recursive: true });
  for (const name of ["screens", "anchors", "fields"]) {
    fs.copyFileSync(path.join(SEED_DIR, "contract", `${name}.json`),
      path.join(targetDir, `tutorial-contract-${name}.json`));
  }
}

async function main() {
  const { payload, envelope, validator } = await importFormatLibs();
  const schemasDir = path.join(FORMAT_REPO, "schemas", "v1");
  const schemas = validator.loadV1Schemas(schemasDir);

  const demo = JSON.parse(
    fs.readFileSync(path.join(SEED_DIR, "source", "rab10-demo.json"), "utf8")
  );
  const templateSteps = JSON.parse(
    fs.readFileSync(path.join(SEED_DIR, "source", "rab10-template-steps.json"), "utf8")
  );
  const tutorialFiles = validateTutorials(path.join(SEED_DIR, "tutorials"));

  const { seedVersion } = JSON.parse(fs.readFileSync(path.join(SEED_DIR, "source", "seed-version.json"), "utf8"));
  if (!Number.isSafeInteger(seedVersion) || seedVersion < 1) {
    throw new Error("seedVersion must be a positive integer");
  }
  if (!fs.existsSync(path.join(ANDROID_REPO, "app", "src", "main"))) {
    throw new Error(`Android source not found at ${ANDROID_REPO}`);
  }

  const tables = buildTables(demo, templateSteps, validator.deterministicUuidV3);
  for (const tutorial of tutorialFiles) {
    validateContent(JSON.parse(tutorial.raw), tables);
  }
  const payloadBuffer = buildPayloadBuffer(tables, payload);
  const { manifest, files } = payload.unpackPayload(payloadBuffer);
  const summary = validator.validateNotebookV1(manifest, files, schemas);

  const encrypted = envelope.encryptEnvelope(payloadBuffer, PASSPHRASE);
  const roundTripped = envelope.decryptEnvelope(encrypted, PASSPHRASE);
  if (!roundTripped.equals(payloadBuffer)) {
    throw new Error("Decrypted envelope did not match original payload");
  }

  const index = {
    version: 1,
    tutorials: tutorialFiles.map(({ name }) => name.slice(0, -5)),
    seedVersion,
    seedSHA256: payload.sha256Hex(encrypted)
  };
  const appleTarget = path.join(CUPCAKE_REPO, "Cupcake", "Resources", "Tutorial");
  const androidTarget = path.join(ANDROID_REPO, "app", "src", "main", "assets", "tutorial");
  writeTargetBundle(appleTarget, encrypted, tutorialFiles, index);
  writeTargetBundle(androidTarget, encrypted, tutorialFiles, index);
  writeTestContract(path.join(CUPCAKE_REPO, "CupcakeTests", "Resources"));
  writeTestContract(path.join(ANDROID_REPO, "app", "src", "test", "resources"));

  const payloadSha256 = payload.sha256Hex(payloadBuffer);
  console.log("Built tutorial-seed-v1.cupcakebackup successfully.");
  console.log(`Payload bytes: ${payloadBuffer.length}`);
  console.log(`Payload sha256: ${payloadSha256}`);
  console.log(`Encrypted bytes: ${encrypted.length}`);
  console.log(`Record counts: ${JSON.stringify(summary.recordCounts)}`);
  console.log(`Attachments: ${summary.attachmentIds.join(", ")}`);
  console.log(`Tutorials copied: ${tutorialFiles.map((f) => f.name).join(", ")}`);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
