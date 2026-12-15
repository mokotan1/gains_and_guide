"""Read a stable debug-app snapshot into memory. Persist only strength history."""
import argparse
import hashlib
import json
from pathlib import Path
import sqlite3
import subprocess

PACKAGE = "com.example.gains_and_guide"
DATABASE = "gains_v5.db"


def snapshot(adb, serial):
    def fetch(*args):
        return subprocess.check_output(
            [adb, "-s", serial, "exec-out", "run-as", PACKAGE, *args],
            timeout=60,
        )

    def check():
        listing = fetch("ls", "-l", "databases").decode().splitlines()
        for line in listing:
            if line.endswith((DATABASE + "-wal", DATABASE + "-journal")):
                if int(line.split()[-4]) > 0:
                    raise RuntimeError("Active journal. Retry when the database is idle.")

    check()
    data = fetch("cat", "databases/" + DATABASE)
    check()
    if data != fetch("cat", "databases/" + DATABASE):
        raise RuntimeError("Snapshot changed during read")
    check()
    db = sqlite3.connect(":memory:")
    db.deserialize(data)
    db.row_factory = sqlite3.Row
    db.execute("PRAGMA query_only = ON")
    if db.execute("PRAGMA integrity_check").fetchone()[0] != "ok":
        raise RuntimeError("SQLite integrity check failed")
    return db


def strength_records(db):
    records = {}
    columns = {
        "workout_history": "id,name,sets,reps,weight,rpe,date,is_deload,is_failed,is_bodyweight,user_id",
        "progression_history": "id,name,weight,date",
        "deload_history": "id,user_id,start_date,end_date,reason,fatigue_score,remaining_sessions",
    }
    for table, fields in columns.items():
        records[table] = [dict(row) for row in db.execute(
            f"SELECT {fields} FROM {table} ORDER BY id"
        )]
    dates = {row["date"][:10] for row in records["workout_history"] if row["date"]}
    commits = records["workout_session_commits"] = []
    for row in db.execute("SELECT * FROM workout_session_commits ORDER BY user_id, session_id"):
        if row["date"] not in dates:
            continue
        timing = json.loads(row["activity_timing_json"] or "{}")
        if timing and not timing.get("strengthSeconds"):
            continue
        commits.append(dict(user_id=row["user_id"], session_id=row["session_id"],
                            date=row["date"], strength_seconds=timing.get("strengthSeconds")))
    reviews = records["workout_session_reviews"] = []
    for row in db.execute("SELECT * FROM workout_session_reviews ORDER BY user_id, date"):
        review = json.loads(row["review_json"])
        if not review.get("recordedStrengthSets"):
            continue
        fields = ("goalLabel", "plannedStrengthSets", "recordedStrengthSets",
                  "successfulStrengthSets", "failedStrengthSets", "isDeloadSession")
        details = {key: review.get(key) for key in fields}
        details["exercises"] = [
            {k: v for k, v in ex.items() if "cardio" not in k.lower()}
            for ex in review["exercises"] if ex.get("isCardio") is False
        ]
        reviews.append(dict(user_id=row["user_id"], date=row["date"], strength_review=details))
    return records


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--adb", required=True)
    parser.add_argument("--serial", required=True)
    args = parser.parse_args()
    db = snapshot(args.adb, args.serial)
    try:
        records = strength_records(db)
        print("Owner groups", [tuple(row) for row in db.execute("""
          SELECT CASE WHEN user_id IS NULL THEN 'null'
                      WHEN substr(user_id, 1, 6)='local_' THEN 'local'
                      WHEN trim(user_id)='' THEN 'empty' ELSE 'other' END,
                 count(*), count(distinct user_id), min(date), max(date),
                 count(distinct date), count(distinct name)
          FROM workout_history GROUP BY 1""")])
    finally:
        db.close()
    raw = json.dumps(records, ensure_ascii=False, allow_nan=False, separators=(",", ":")).encode()
    folder = Path(__file__).resolve().parents[1] / "private_backups"
    folder.mkdir(exist_ok=True)
    out = folder / ("strength-" + hashlib.sha256(raw).hexdigest()[:16] + ".json")
    if not out.exists():
        with out.open("xb") as f:
            f.write(raw)
    if out.read_bytes() != raw:
        raise RuntimeError("Snapshot verification failed")
    print("Verified", out.name, len(raw), {k: len(v) for k, v in records.items()})


if __name__ == "__main__":
    main()
