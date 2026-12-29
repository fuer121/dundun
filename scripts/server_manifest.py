"""Read-only production inventory. Sent over stdin; compatible with Python 3.6."""
import hashlib
import json
from pathlib import Path
import subprocess


def runtime(path):
    return (path.suffix in {'.js', '.cjs', '.mjs', '.json'}
            and not path.name.endswith('.test.js') and path.name != 'simulator.js')


def manifest(directory, started=None):
    result = {}
    for path in sorted(directory.iterdir()):
        if not runtime(path):
            continue
        if path.is_symlink() or not path.is_file():
            raise ValueError('Unexpected file type: ' + path.name)
        result[path.name] = hashlib.sha256(path.read_bytes()).hexdigest()
        if started is not None and path.stat().st_ctime >= started:
            raise ValueError('Restart required after changing ' + path.name)
    return result


def service(field):
    return subprocess.check_output(['systemctl', 'show', 'dundun.service', '-p', field],
                                   universal_newlines=True).strip().split('=', 1)[1]


if __name__ == '__main__':
    directory = Path('/opt/dundun')
    pid = service('MainPID')
    if service('ActiveState') != 'active' or pid == '0' or service('WorkingDirectory') != str(directory):
        raise SystemExit('Unexpected service state or directory')
    # systemd reports whole seconds; allow files installed in the startup second.
    started = int(subprocess.check_output(['date', '-d', service('ActiveEnterTimestamp'), '+%s']))
    files = manifest(directory, started + 1)
    if service('MainPID') != pid or service('ActiveState') != 'active':
        raise SystemExit('Service restarted during verification')
    print(json.dumps(files, sort_keys=True))
