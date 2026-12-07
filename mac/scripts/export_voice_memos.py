#!/usr/bin/env python3
"""Export local Apple Voice Memos without modifying the source recordings."""

import argparse
from contextlib import closing
from datetime import datetime
import errno
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import sqlite3
import sys
import tempfile
import unicodedata

SOURCE = Path.home() / "Library/Group Containers/group.com.apple.VoiceMemos.shared/Recordings"
DEFAULT_OUTPUT = Path.home() / "voice-memos-export"
MANIFEST = ".voice-memos-export.json"
LOCK = ".voice-memos-export.lock"
APPLE_EPOCH = 978307200


def sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def name_key(name):
    return unicodedata.normalize("NFC", name).casefold()


def safe_title(title):
    title = re.sub(r"[/\x00-\x1f:]", "_", title)
    return title.encode("utf-8")[:200].decode("utf-8", "ignore") or "Untitled"


def exists(path):
    return path.exists() or path.is_symlink()


def matches(path, digest):
    return not path.is_symlink() and path.is_file() and sha256(path) == digest


def load_manifest(path):
    if not exists(path):
        return {"version": 1, "records": []}
    if path.is_symlink() or not path.is_file():
        raise ValueError(f"Invalid manifest path: {path}")
    with path.open(encoding="utf-8") as stream:
        data = json.load(stream)
    if data.get("version") != 1 or not isinstance(data.get("records"), list):
        raise ValueError("Unsupported manifest format")
    claimed = set()
    for entry in data["records"]:
        name = entry["filename"]
        if (not isinstance(name, str) or Path(name).name != name
                or not name.startswith("voicememo_") or not name.endswith(".m4a")
                or name_key(name) in claimed):
            raise ValueError(f"Invalid or duplicate manifest filename: {name!r}")
        if (not isinstance(entry["id"], str) or not entry["id"]
                or not re.fullmatch(r"[0-9a-f]{64}", entry["sha256"])
                or not isinstance(entry["stem"], str)
                or entry["state"] not in ("pending", "complete")):
            raise ValueError("Invalid manifest record")
        claimed.add(name_key(name))
    return data


def save_manifest(path, data):
    fd, temporary = tempfile.mkstemp(prefix=".manifest-", dir=path.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as stream:
            json.dump(data, stream, ensure_ascii=False, indent=2)
            stream.write("\n")
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temporary, path)
        sync_dir(path.parent)
    finally:
        Path(temporary).unlink(missing_ok=True)


def sync_dir(path):
    fd = os.open(path, os.O_RDONLY)
    try:
        try:
            os.fsync(fd)
        except OSError as error:
            if error.errno not in (errno.EINVAL, errno.ENOTSUP):
                raise
    finally:
        os.close(fd)


def copy_verified(src, dst, digest, timestamp):
    # Publish only a fully verified file, never replacing an existing path.
    fd, temporary = tempfile.mkstemp(prefix=".audio-", dir=dst.parent)
    os.close(fd)
    temporary = Path(temporary)
    try:
        shutil.copy2(src, temporary)
        if sha256(temporary) != digest:
            raise IOError("Copy verification failed or source changed")
        os.utime(temporary, (timestamp, timestamp))
        with temporary.open("rb") as stream:
            os.fsync(stream.fileno())
        os.link(temporary, dst)
        sync_dir(dst.parent)
    finally:
        temporary.unlink(missing_ok=True)


def allocate_name(stem, output, entries):
    taken = {name_key(p.name) for p in output.iterdir()}
    taken.update(name_key(e["filename"]) for e in entries)
    number = 1
    while True:
        suffix = "" if number == 1 else f"_{number:02d}"
        name = f"{stem}{suffix}.m4a"
        if name_key(name) not in taken:
            return name
        number += 1


def export_one(row, source, output, data, manifest):
    recording_id = row.get("ZUNIQUEID")
    if not isinstance(recording_id, str) or not recording_id.strip():
        raise ValueError("Missing or unsupported ZUNIQUEID")
    title = (row.get("ZENCRYPTEDTITLE") or row.get("ZCUSTOMLABELFORSORTING")
             or row.get("ZCUSTOMLABEL") or "Untitled")
    if not isinstance(title, str):
        raise ValueError("Unsupported title format")
    timestamp = row["ZDATE"] + APPLE_EPOCH
    date = datetime.fromtimestamp(timestamp).strftime("%Y%m%d")
    stem = f"voicememo_{date}_{safe_title(title)}"
    src = (source / (row.get("ZPATH") or "")).resolve()
    if source not in src.parents:
        raise ValueError("Audio path outside source directory")
    if not src.is_file() or src.stat().st_size == 0:
        raise FileNotFoundError("Audio not available locally")
    if src.suffix.lower() != ".m4a":
        raise ValueError("Unexpected audio format")
    digest = sha256(src)
    entries = data["records"]
    entry = next((e for e in entries if e["id"] == recording_id
                  and e["sha256"] == digest and e["stem"] == stem), None)
    if entry is None:
        entry = {"id": recording_id, "sha256": digest, "stem": stem,
                 "filename": allocate_name(stem, output, entries), "state": "pending"}
        entries.append(entry)
        # Reserve the identity and path before publishing the audio. A restart
        # after publication but before completion can recover the pending row.
        save_manifest(manifest, data)
    dst = output / entry["filename"]
    if exists(dst):
        if not matches(dst, digest):
            raise FileExistsError(f"Existing export differs; not overwritten: {dst}")
        if entry["state"] != "complete":
            entry["state"] = "complete"
            save_manifest(manifest, data)
        return "Skipped", dst
    copy_verified(src, dst, digest, timestamp)
    entry["state"] = "complete"
    save_manifest(manifest, data)
    return "Exported", dst


def export(source, output):
    source = source.expanduser().resolve()
    output = output.expanduser().resolve()
    if output == source or source in output.parents or output in source.parents:
        raise ValueError("Output must be separate from the source directory")
    db_path = source / "CloudRecordings.db"
    with closing(sqlite3.connect(db_path.as_uri() + "?mode=ro", uri=True)) as db:
        db.row_factory = sqlite3.Row
        rows = db.execute("SELECT * FROM ZCLOUDRECORDING ORDER BY ZDATE, Z_PK").fetchall()
    output.mkdir(parents=True, exist_ok=True)
    manifest = output / MANIFEST
    counts = {"Exported": 0, "Skipped": 0, "Failed": 0}
    # Keep the lock file: deleting it would allow concurrent runs to lock
    # different inodes. The manifest and lock belong to the output directory.
    lock_fd = os.open(output / LOCK, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
    with os.fdopen(lock_fd, "r+") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        data = load_manifest(manifest)
        seen = set()
        for raw in rows:
            row = dict(raw)
            try:
                recording_id = row.get("ZUNIQUEID")
                if recording_id in seen:
                    raise ValueError(f"Duplicate ZUNIQUEID in source: {recording_id!r}")
                seen.add(recording_id)
                status, dst = export_one(row, source, output, data, manifest)
                counts[status] += 1
                print(f"[{status.upper()}] {dst.name}")
            except (OSError, ValueError, TypeError, KeyError, OverflowError) as error:
                counts["Failed"] += 1
                print(f"[ERROR] {row.get('ZUNIQUEID')!r}: {error}", file=sys.stderr)
    print(f"\nTotal:    {len(rows)}")
    for status, count in counts.items():
        print(f"{status + ':':9} {count}")
    print(f"Output:   {output}")
    return int(bool(counts["Failed"]))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("-o", "--output", type=Path, default=DEFAULT_OUTPUT,
                        help=f"output directory (default: {DEFAULT_OUTPUT})")
    args = parser.parse_args()
    try:
        return export(SOURCE, args.output)
    except (OSError, sqlite3.Error, ValueError, TypeError, KeyError) as error:
        print(f"[ERROR] {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
