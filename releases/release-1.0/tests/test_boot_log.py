import subprocess
import tempfile
from pathlib import Path

root = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory() as t:
    d = Path(t)
    subprocess.run(
        ['cc', '-O2', '-Wall', '-Wextra', '-Werror',
         '-I' + str(root / 'tests/stubs'), '-I' + str(root / 'source'),
         str(root / 'tests/test_boot_log.c'), '-o', str(d / 'test')],
        check=True)
    subprocess.run([str(d / 'test')], check=True)
