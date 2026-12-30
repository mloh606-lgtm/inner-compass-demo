#!/usr/bin/env python3
"""APX V13.11 -> Inner Compass batch converter (offline, no network).

Requires openpyxl. Run:
  python adapters/apx.py workbook.xlsm mapping.csv batch.json
Mapping headers: assessment_reference,candidate_id,person_id,assignment_id
The mapping must be approved by an authorised operator against the destination
organisation's assignment register. No fuzzy name/email matching, no automatic
submission. Only explicitly mapped records are exported. Output contains sensitive
assessment results; do not commit it or upload it to the public demo.
"""
import argparse
import csv
import datetime as dt
import json
import math
import uuid
from pathlib import Path
from zoneinfo import ZoneInfo

SCORES = {"score":"Result_7_SCORE","role_fit":"Result_11_ROLE FIT",
          "flex":"Result_12_Flex","strategic_tilt":"Result_13_Strategic Tilt",
          "tilt":"Result_14_Tilt","ser":"Result_5_SER",
          "eight_frame":"Result_6_8-FRAME","range":"Result_8_RANGE",
          "nine_grid":"Result_9_9-GRID","role":"Result_10_ROLE"}
DIMENSIONS = {key: f"Result_{i}_{label}" for i,key,label in [
 (37,"growth_orientation","Growth orientation"),(38,"stretch_orientation","Stretch orientation"),
 (39,"change_receptivity","Change receptivity"),(40,"personal_accountability","Personal accountability"),
 (41,"behavioural_flexibility","Behavioural flexibility"),(42,"leadership_scalability","Leadership scalability"),
 (43,"commercial_renewal","Commercial renewal"),(44,"openness_to_challenge","Openness to challenge"),
 (45,"vision","Vision"),(46,"orientation","Orientation"),(47,"systematize","Systematize"),
 (48,"strategize","Strategize"),(49,"inspire_shared_vision","Inspire a shared vision"),
 (50,"challenge_process","Challenge the process"),(51,"model_way","Model the way"),
 (52,"enable_others","Enable others to act"),(53,"encourage_heart","Encourage the heart")]}
REQUIRED = {"Assessment reference","Candidate ID","Run date","Result_16_Version",
            "Result_56_Export status",*SCORES.values(),*DIMENSIONS.values()}
def key(v):
    return str(v).strip() if v is not None else ""
def canonical_uuid(v):
    return str(uuid.UUID(key(v)))
def clean(v):
    if v is None or v == "": return None
    if isinstance(v,float) and not math.isfinite(v): raise ValueError("Non-finite assessment value")
    if isinstance(v,(str,int,float,bool)): return v
    raise ValueError("Unexpected assessment value type")
def convert(rows, mapping, timezone="Asia/Kuala_Lumpur"):
    found = {}; used = set()
    tz=ZoneInfo(timezone)
    for r in rows:
        k=(key(r.get("Assessment reference")),key(r.get("Candidate ID")))
        if k not in mapping: continue
        if k in found: raise ValueError("Duplicate mapped APX record")
        m=mapping[k]
        a=canonical_uuid(m["assignment_id"]); p=canonical_uuid(m["person_id"])
        if a in used: raise ValueError("Duplicate destination assignment")
        used.add(a)
        if key(r["Result_56_Export status"])!="PDF created": raise ValueError("Mapped run has no completed export")
        v=key(r["Result_16_Version"]); timestamp=r["Run date"]
        if not v or not isinstance(timestamp,dt.datetime): raise ValueError("Version or run date unavailable")
        if timestamp.tzinfo is None: timestamp=timestamp.replace(tzinfo=tz)
        if timestamp>dt.datetime.now(dt.timezone.utc): raise ValueError("Run date is in future")
        if isinstance(r["Result_7_SCORE"],bool) or not isinstance(r["Result_7_SCORE"],(int,float)): raise ValueError("Missing numeric APX score")
        scores={name:clean(r[col]) for name,col in SCORES.items() if clean(r[col]) is not None}
        dims={name:clean(r[col]) for name,col in DIMENSIONS.items() if clean(r[col]) is not None}
        for name,col in [("role_fit_classification","Result_22_Role fit classification"),
                         ("readiness_reference","Result_23_Readiness"),
                         ("growth_scope","Result_32_Growth scope"),
                         ("next_level_priority","Result_55_Next-level priority"),
                         ("eight_frame_description","Result_54_8-frame description")]:
            val=clean(r.get(col))
            if val is not None: dims[name]=val
        found[k]={"assignment_id":a,"person_id":p,"product_id":"apx","version":v,
                  "completed_at":timestamp.isoformat(),"native_scores":scores,
                  "dimensions":dims,"strengths":[],"development":[]}
    if not mapping or set(found)!=set(mapping): raise ValueError("One or more approved mappings were not found")
    return {"source":"APX V13.11 cohort export","records":list(found.values())}
def main():
    import openpyxl
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("workbook"); parser.add_argument("mapping"); parser.add_argument("output")
    parser.add_argument("--timezone",default="Asia/Kuala_Lumpur")
    args=parser.parse_args()
    mapping={}
    with open(args.mapping,newline="",encoding="utf-8-sig") as f:
        for r in csv.DictReader(f):
            k=(key(r["assessment_reference"]),key(r["candidate_id"]))
            if not all(k) or k in mapping: raise ValueError("Empty or duplicate mapping")
            mapping[k]=r
    workbook=openpyxl.load_workbook(args.workbook,read_only=True,data_only=True)
    try:
        sheet=workbook["APX_RUN_RECORDS"]
        rows=sheet.values; headers=next(rows)
        if not REQUIRED.issubset(headers): raise ValueError("Unexpected APX export schema")
        batch=convert((dict(zip(headers,r)) for r in rows),mapping,args.timezone)
    finally: workbook.close()
    with Path(args.output).open("x",encoding="utf-8") as f:
        json.dump(batch,f,allow_nan=False,ensure_ascii=False,indent=2)
    print(f"Prepared {len(batch['records'])} mapped results; no database submission.")
if __name__=="__main__": main()
