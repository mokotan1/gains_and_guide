"""Verify the static preview before and after artifact transfer, without credentials."""
import hashlib
import json
from pathlib import Path
import re
import sys


PUBLIC = re.compile(
    r'(?:index|404|_not-found|privacy)\.html|index\.txt|_not-found\.txt|mark\.svg|'
    r'(?:_not-found/)?(?:__next\.[\w.-]+/)?__[^/]+\.txt|'
    r'generated/(?:exercises\.json|foods\.gz|food-api\.json|training\.webp)|'
    r'_next/static/[\w.-]+/[\w.-]+\.(?:js|css|woff2)'
)
PRIVATE = re.compile(rb'\.supabase\.co\b|sb_(?:secret|publishable)_[A-Za-z0-9_-]{8,}|'
                     rb'ADMIN_DEMO_PASSWORD|/api/dashboard|/api/actions|/admin\.js')


def validate(directory):
    root = Path(directory)
    if root.is_symlink() or not root.is_dir():
        raise ValueError("Expected a static directory")
    manifest = {}
    for path in sorted(root.rglob('*')):
        name = path.relative_to(root).as_posix()
        if path.is_symlink():
            raise ValueError("Unexpected link in export")
        if path.is_dir():
            continue
        if not PUBLIC.fullmatch(name) or not path.is_file():
            raise ValueError(f"Unexpected preview file: {name}")
        body = path.read_bytes()
        if not body or PRIVATE.search(body):
            raise ValueError(f"Empty asset or non-preview configuration: {name}")
        manifest[name] = hashlib.sha256(body).hexdigest()
    for name in ('index.html', 'generated/exercises.json', 'generated/food-api.json', 'generated/foods.gz'):
        if name not in manifest:
            raise ValueError(f"Required preview file missing: {name}")
    if json.loads((root / 'generated/food-api.json').read_bytes()) != {}:
        raise ValueError("Preview must not configure a hosted food service")
    if not any(name.endswith('.js') for name in manifest):
        raise ValueError("Missing client scripts")
    return hashlib.sha256(json.dumps(manifest, sort_keys=True).encode()).hexdigest()


def check_worker(directory):
    worker = Path(directory)
    config = json.loads((worker / 'worker.config.json').read_bytes())
    if (config.get('name') != 'gains-guide-web-preview'
            or set(config) - {'name', 'compatibilityDate'}
            or {p.name for p in worker.iterdir()} != {'worker.config.json', 'assets'}):
        raise ValueError("Expected only the dedicated static preview Worker")
    return validate(worker / 'assets')


if __name__ == '__main__':
    digest = check_worker(sys.argv[1]) if '--worker' in sys.argv[3:] else validate(sys.argv[1])
    if len(sys.argv) > 2 and digest != sys.argv[2]:
        sys.exit("Artifact differs from the web job")
    print(digest)
