# Tutorial Seed

This folder is the single source of truth for the offline tutorial notebook bundled in both the Apple (`Cupcake`) and Android (`CupcakeLIMS`) apps.

## Contents

- `source/rab10-demo.json`: shared Rab10 expression and purification dataset used by both `Scripts/seed_appstore_demo.py` and `build-seed.mjs`.
- `source/rab10-template-steps.json`: `<cupcake-reagent>` dynamic template step markup compiled by `build-seed.mjs` into `%<stepReagentId>.scaled_quantity%`, `%<stepReagentId>.quantity%`, `%<stepReagentId>.unit%`, and `%<stepReagentId>.name%` tokens and corresponding `step_reagents` rows.
- `source/seed-version.json`: monotonic integer seed version (`4`) embedded into `tutorials/index.json` to drive transactional tutorial notebook upgrades.
- `attachments/`: small media files bundled into the sample session (`33333333-0001-4000-8000-000000000002.png` and `33333333-0001-4000-8000-000000000003.m4a`, under 500 KB total).
- `records/`: generated portable format v1 NDJSON record files written by `build-seed.mjs`.
- `tutorials/`: shared tutorial step definitions (`run-a-session.json`, `use-a-reagent.json`, `project-and-job.json`, `template-reagents.json`, `author-a-protocol.json`, `bench-mode.json`, `lab-annotations.json`, `manage-inventory.json`, `bench-mode-commands.json`, `explore-instruments.json`, `rich-media-notes.json`, `active-timers.json`, `find-your-way-around.json`, `describe-job-samples.json`).
- `build-seed.mjs`: deterministic builder that validates the seed against `cupcake-portable-format` v1 schemas, encrypts it with passphrase `cupcake-tutorial-seed-v1`, and writes the output bundle and tutorial JSON files into both apps.

## Identifier policy

- Every seeded record uses a fixed, deterministic UUID so tutorial completion rules can reference specific records across rebuilds.
- All mutable records (`protocols`, `sections`, `steps`, `reagents`, `step_reagents`, `stored_reagents`, `reagent_actions`, `sessions`, `annotations`, `time_keepers`, `projects`, `instrument_jobs`, `metadata_tables`) keep `sourceServerId: null`.
- Only portable format v1 server-keyed reference containers use a dedicated tutorial-only `sourceServerId` range:
  - `storage_objects`: `900000001`..`900000003` (`Cold Room Shelf A`, `-20°C Freezer`, `Chemical Cabinet`)
  - `instruments`: `900000101`..`900000105`
  - `metadata_tables`: `900000201` (`Rab10 QC Samples`, linked to the seeded job through `metadataTableServerId`). Its columns use negative `localTempColumnId` values (`-900000300`..`-900000303`) so both apps treat them as locally created and editable offline.

## How to rebuild

Prerequisites: Node.js 18+ and a local checkout of `cupcake-portable-format`.

```sh
node TutorialSeed/build-seed.mjs
```

Optional environment variables:

- `CUPCAKE_PORTABLE_FORMAT`: path to the `cupcake-portable-format` repo (default `~/Documents/GitHub/cupcake-portable-format`).
- `CUPCAKE_ANDROID_REPO`: path to the `CupcakeLIMS` Android repo (default `~/AndroidStudioProjects/CupcakeLIMS`).

Outputs written by the script:

- `TutorialSeed/records/*.ndjson`
- `Cupcake/Resources/Tutorial/tutorial-seed-v1.cupcakebackup`
- `Cupcake/Resources/Tutorial/tutorials/*.json`
- `<CupcakeLIMS>/app/src/main/assets/tutorial/tutorial-seed-v1.cupcakebackup`
- `<CupcakeLIMS>/app/src/main/assets/tutorial/tutorials/*.json`

## Verification

1. Run `node TutorialSeed/build-seed.mjs` twice and confirm the printed `Payload sha256` is identical on both runs (only the envelope's random salt and nonce change).
2. Run `node tools/conformance.mjs` inside `cupcake-portable-format`.
3. Run the Apple and Android backup restore unit tests against `tutorial-seed-v1.cupcakebackup`.

## Authoring tutorials

Add the definition as `tutorials/<id>.json`, with an ID that matches its filename and a `topic` from `contract/topics.json`, then add it to `tutorials/order.json` in display order, next to the other tutorials with the same topic. The apps group the tutorial list by topic and search titles, summaries, topics and step titles. Keep step IDs stable. Increase the definition's `version` when inserting, removing, or reordering its steps. The frozen `source/legacy-progress-v1.json` maps progress saved by the original tutorial release.

For a new screen, register the screen on both clients and add it to `contract/screens.json`. For a new control, attach its anchor on each client and list the effective identifiers in `contract/anchors.json`. For a new completion field, expose it through both evaluators and describe its type or seed reference in `contract/fields.json`.

Increase `seedVersion` in `source/seed-version.json` when the bundled records or attachments change. Tutorial copy edits can retain the seed version. The builder emits `tutorials/index.json` with the catalog order, seed version, and encrypted seed digest. Compare Apple and Android outputs from the same run because each run creates a fresh encrypted envelope.
