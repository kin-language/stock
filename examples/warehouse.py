"""Create a disposable Stock warehouse from the project root."""

import sqlite3
import subprocess
import sys
from pathlib import Path

path = Path(sys.argv[1])
if path.parent.stat().st_mode & 0o077 or any(path.parent.iterdir()):
    sys.exit('Use an empty private directory created by mktemp -d')
path.touch(mode=0o600, exist_ok=False)
db = sqlite3.connect(path)
if db.execute('PRAGMA journal_mode=WAL').fetchone() != ('wal',):
    sys.exit('Could not enable WAL')
db.close()

subprocess.run([
    'kin', 'migrate', 'apply', 'warehouse', f'--allow-sqlite-migrate=warehouse={path}',
], check=True, stdout=sys.stderr)

db = sqlite3.connect(path)
db.executescript(Path('examples/bins.sql').read_text(encoding='utf-8'))
db.close()
