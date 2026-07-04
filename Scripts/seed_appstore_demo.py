#!/usr/bin/env python3
import json
import pathlib
import sys
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timedelta, timezone

BASE_URL = "http://127.0.0.1:8002/api/v1/"
USERNAME = "appstoredemo"
PASSWORD = "AppStoreDemo123!"

DEMO_DATA_PATH = pathlib.Path(__file__).resolve().parent.parent / "TutorialSeed" / "source" / "rab10-demo.json"
DEMO_DATA = json.loads(DEMO_DATA_PATH.read_text(encoding="utf-8"))

PROTOCOL_TITLE = DEMO_DATA["protocolTitle"]
SECTIONS = DEMO_DATA["sections"]
REAGENTS = [
    {
        "name": item["name"],
        "unit": item["unit"],
        "quantity": item["quantity"],
        "attach": [tuple(pair) for pair in item["attach"]],
    }
    for item in DEMO_DATA["reagents"]
]
STORAGE_LOCATIONS = DEMO_DATA["storageLocations"]
INSTRUMENTS = DEMO_DATA["instruments"]
SESSION_NAME = DEMO_DATA["sessionName"]
PROJECT_NAME = DEMO_DATA["projectName"]
PROJECT_DESCRIPTION = DEMO_DATA["projectDescription"]
QC_LAB_GROUP_NAME = DEMO_DATA["qcLabGroupName"]
QC_JOB_NAME = DEMO_DATA["qcJobName"]
QC_TEMPLATE_NAME = DEMO_DATA["qcTemplateName"]


def api_url(path: str) -> str:
    return BASE_URL + path


def die(message: str) -> None:
    print(f"ERROR: {message}", file=sys.stderr)
    sys.exit(1)


def http_request(method, url, body=None, headers=None, timeout=30):
    data = json.dumps(body).encode("utf-8") if body is not None else None
    req = urllib.request.Request(url, data=data, method=method)
    req.add_header("Content-Type", "application/json")
    for key, value in (headers or {}).items():
        req.add_header(key, value)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            status = resp.status
            payload = resp.read()
    except urllib.error.HTTPError as e:
        status = e.code
        payload = e.read()
    text = payload.decode("utf-8", errors="replace")
    parsed = None
    if text:
        try:
            parsed = json.loads(text)
        except json.JSONDecodeError:
            parsed = None
    return status, text, parsed


def main() -> None:
    print(f"Logging in as {USERNAME}...")
    status, text, parsed = http_request(
        "POST", api_url("auth/login/"), body={"username": USERNAME, "password": PASSWORD}
    )
    if status != 200:
        die(f"login failed: {status} {text}")
    access_token = parsed["access_token"]

    print("Exchanging for a device token...")
    status, text, parsed = http_request(
        "POST",
        api_url("device-tokens/"),
        body={"label": "AppStore Demo Seed Script", "description": "", "permission": "write"},
        headers={"Authorization": f"Bearer {access_token}"},
    )
    if status not in (200, 201):
        die(f"device token creation failed: {status} {text}")
    device_token = parsed["token"]
    auth = {"Authorization": f"DeviceToken {device_token}"}

    def post(path, body):
        status, text, parsed = http_request("POST", api_url(path), body=body, headers=auth)
        if status not in (200, 201):
            die(f"POST {path} failed: {status} {text}")
        return parsed

    def get(path, params=None):
        url = api_url(path)
        if params:
            url += "?" + urllib.parse.urlencode(params)
        status, text, parsed = http_request("GET", url, headers=auth)
        if status != 200:
            die(f"GET {path} failed: {status} {text}")
        return parsed

    def patch(path, body):
        status, text, parsed = http_request("PATCH", api_url(path), body=body, headers=auth)
        if status not in (200, 201):
            die(f"PATCH {path} failed: {status} {text}")
        return parsed

    def seed_qc_job() -> None:
        print("Checking for an existing QC metadata review job...")
        existing_jobs = get("instrument-jobs/", params={"search": QC_JOB_NAME})
        for item in existing_jobs.get("results", []):
            if item["job_name"] == QC_JOB_NAME:
                print(f"Job '{QC_JOB_NAME}' already exists (id {item['id']}) for this user, skipping.")
                return

        print(f"Creating lab group '{QC_LAB_GROUP_NAME}'...")
        lab_group_dto = post(
            "lab-groups/", {"name": QC_LAB_GROUP_NAME, "description": "Demo lab group", "allow_process_jobs": True}
        )
        lab_group_id = lab_group_dto["id"]
        print(f"  lab group id {lab_group_id}")

        print(f"Creating project '{PROJECT_NAME}'...")
        project_dto = post(
            "projects/",
            {"project_name": PROJECT_NAME, "project_description": PROJECT_DESCRIPTION},
        )
        project_id = project_dto["id"]
        print(f"  project id {project_id}")

        print(f"Creating job '{QC_JOB_NAME}'...")
        job_dto = post(
            "instrument-jobs/",
            {"job_type": "analysis", "job_name": QC_JOB_NAME, "project": project_id, "lab_group": lab_group_id},
        )
        job_id = job_dto["id"]
        print(f"  job id {job_id}")

        print(f"Creating reusable template '{QC_TEMPLATE_NAME}' from the 'human' schema (has characteristics[organism])...")
        template_dto = post(
            "metadata-table-templates/create_from_schema/", {"name": QC_TEMPLATE_NAME, "schemas": ["human"]}
        )
        template_id = template_dto["id"]
        patch(f"metadata-table-templates/{template_id}/", {"visibility": "group", "lab_group": lab_group_id})
        print(f"  template id {template_id} (shared with '{QC_LAB_GROUP_NAME}')")

    print("Checking for an existing demo protocol...")
    existing = get("protocols/", params={"search": PROTOCOL_TITLE})
    for item in existing.get("results", []):
        if item["protocol_title"] == PROTOCOL_TITLE:
            print(f"Protocol '{PROTOCOL_TITLE}' already exists (id {item['id']}) for this user, skipping seed.")
            print("Delete it first (or use a fresh account) if you want to re-seed from scratch.")
            seed_qc_job()
            return

    print(f"Creating protocol '{PROTOCOL_TITLE}'...")
    protocol = post("protocols/", {"protocol_title": PROTOCOL_TITLE, "protocol_description": None, "enabled": True})
    protocol_id = protocol["id"]
    print(f"  protocol id {protocol_id}")

    step_ids = {}
    for section_index, section in enumerate(SECTIONS):
        section_dto = post(
            "sections/",
            {
                "protocol": protocol_id,
                "section_description": section["name"],
                "section_duration": None,
                "order": section_index,
            },
        )
        section_id = section_dto["id"]
        print(f"  section {section_index} '{section['name']}' -> id {section_id}")
        for step_index, step in enumerate(section["steps"]):
            step_dto = post(
                "steps/",
                {
                    "protocol": protocol_id,
                    "step_section": section_id,
                    "step_description": step["description"],
                    "step_duration": step["duration"],
                    "order": step_index,
                },
            )
            step_ids[(section_index, step_index)] = step_dto["id"]
        print(f"    {len(section['steps'])} steps created")

    print("Creating instruments...")
    instrument_ids = []
    for instrument in INSTRUMENTS:
        dto = post(
            "instruments/",
            {
                "instrument_name": instrument["name"],
                "instrument_description": instrument["description"],
                "enabled": True,
                "accepts_bookings": True,
                "allow_overlapping_bookings": False,
            },
        )
        instrument_ids.append(dto["id"])
        print(f"  {instrument['name']} -> id {dto['id']}")

    print("Creating storage locations...")
    storage_ids = []
    for location in STORAGE_LOCATIONS:
        dto = post(
            "storage-objects/",
            {"object_name": location["name"], "object_type": location["type"], "object_description": None, "stored_at": None},
        )
        storage_ids.append(dto["id"])
        print(f"  {location['name']} -> id {dto['id']}")

    print("Creating reagents and attaching them to steps...")
    for i, reagent in enumerate(REAGENTS):
        reagent_dto = post("reagents/", {"name": reagent["name"], "unit": reagent["unit"]})
        reagent_id = reagent_dto["id"]

        storage_id = storage_ids[i % len(storage_ids)]
        post(
            "stored-reagents/",
            {
                "reagent": reagent_id,
                "storage_object": storage_id,
                "quantity": reagent["quantity"],
                "barcode": None,
                "expiration_date": None,
                "low_stock_threshold": None,
                "shareable": False,
                "access_all": False,
                "notify_on_low_stock": False,
            },
        )

        for section_index, step_index in reagent["attach"]:
            step_id = step_ids.get((section_index, step_index))
            if step_id is None:
                print(f"  WARNING: no step at ({section_index}, {step_index}) for {reagent['name']}")
                continue
            post(
                "step-reagents/",
                {
                    "step": step_id,
                    "reagent_id": reagent_id,
                    "quantity": reagent["quantity"],
                    "scalable": False,
                    "scalable_factor": 1.0,
                },
            )
        print(f"  {reagent['name']} -> id {reagent_id}, attached to {len(reagent['attach'])} step(s)")

    print("Booking instruments for today...")
    now = datetime.now(timezone.utc)
    for instrument, instrument_id in zip(INSTRUMENTS, instrument_ids):
        start = now + timedelta(hours=instrument["start_offset_hours"])
        end = start + timedelta(minutes=instrument["duration_minutes"])
        post(
            "instrument-usage/",
            {
                "instrument": instrument_id,
                "time_started": start.isoformat(),
                "time_ended": end.isoformat(),
                "description": instrument["booking_description"],
                "maintenance": False,
            },
        )
        print(f"  booked {instrument['name']} {start.strftime('%H:%M')}-{end.strftime('%H:%M')}")

    print(f"Creating session '{SESSION_NAME}'...")
    session_dto = post("sessions/", {"name": SESSION_NAME, "enabled": True, "protocols": [protocol_id]})
    print(f"  session id {session_dto['id']}")

    seed_qc_job()

    print("\nDone. Seeded:")
    print(f"  1 protocol ({len(SECTIONS)} sections, {sum(len(s['steps']) for s in SECTIONS)} steps)")
    print(f"  {len(INSTRUMENTS)} instruments, each booked for today")
    print(f"  {len(STORAGE_LOCATIONS)} storage locations, {len(REAGENTS)} reagents")
    print("  1 session")
    print(f"  1 lab group ('{QC_LAB_GROUP_NAME}'), 1 project ('{PROJECT_NAME}'), 1 job ('{QC_JOB_NAME}')")
    print(f"  1 reusable template ('{QC_TEMPLATE_NAME}', from the 'human' schema, includes characteristics[organism])")


if __name__ == "__main__":
    main()
