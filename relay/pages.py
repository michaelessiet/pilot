"""Adds the phone page of this checkout to pages.json: what a tunnel open to everyone lets a Mac
show there. Run it when assets/web changes, and deploy before that Pilot goes out.

    python3 relay/pages.py           adds what is new (what older Pilots show stays)
    python3 relay/pages.py --check   says whether anything is missing
"""
import hashlib, json, pathlib, sys

here = pathlib.Path(__file__).resolve().parent
kept = here / "pages.json"
pages = json.loads(kept.read_text()) if kept.exists() else {}
new = {hashlib.sha256(f.read_bytes()).hexdigest(): f.name for f in sorted((here.parent / "assets/web").iterdir()) if f.is_file()}
missing = [name for h, name in new.items() if h not in pages]
if "--check" in sys.argv[1:]:
    print("missing: " + ", ".join(missing) if missing else "nothing is missing")
    sys.exit(1 if missing else 0)
kept.write_text(json.dumps({**pages, **new}, indent=1) + "\n")
print(f"{len(missing)} added, {len({**pages, **new})} in all")
