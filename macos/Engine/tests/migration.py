"""Exercise the shipped migration script against isolated launchd and socket stand-ins."""
from pathlib import Path
import os
import subprocess
import tempfile

SOURCE = Path(__file__).resolve().parents[1]
OLD, NEW = "cc.chlc.batt", "io.github.leafhao.WattDeck.engine"


def scenario(root, fail_health):
    scripts = root / "scripts"
    bin_dir = root / "bin"
    agents = root / "LaunchDaemons"
    state = root / "state"
    for directory in (scripts, bin_dir, agents, state):
        directory.mkdir()
    (agents / (OLD + ".plist")).touch()
    (scripts / "engine").write_text("test engine")
    (scripts / "engine.plist").write_bytes((SOURCE / "engine.plist").read_bytes())
    (state / (OLD + ".running")).touch()
    legacy = root / "batt.json"
    legacy.write_text('{"limit":78}')
    base = root / "Engine"
    program = (SOURCE / "manage").read_text()
    program = program.replace("/Library/Application Support/WattDeck/Engine", str(base))
    program = program.replace("/Library/LaunchDaemons", str(agents)).replace("/etc/batt.json", str(legacy))
    program = program.replace("export PATH=/usr/bin:", "export PATH=" + str(bin_dir) + ":/usr/bin:")
    program = program.replace("-o root -g wheel ", "").replace("-o root -g admin ", "")
    (scripts / "manage").write_text(program)
    shims = {
        "launchctl": '''key=${2#system/}
case "$1" in
 print-disabled) true ;;
 print) test -f "$STATE/$key.running" ;;
 bootout) rm "$STATE/$key.running" ;;
 disable) touch "$STATE/$key.disabled" ;;
 enable) rm -f "$STATE/$key.disabled" ;;
 bootstrap) name=$(basename "$3" .plist); test ! -e "$STATE/$name.disabled" && touch "$STATE/$name.running" ;;
 *) exit 2 ;;
esac''',
        "curl": '''case "$*" in *batt.sock*) exit 1;; *) test "$FAIL" = no ;; esac''',
        "sleep": "exit 0",
    }
    for name, text in shims.items():
        path = bin_dir / name
        path.write_text("#!/bin/bash\n" + text + "\n")
        path.chmod(0o755)
    env = dict(os.environ, STATE=str(state), FAIL="yes" if fail_health else "no")
    def call(action):
        return subprocess.run(["/bin/bash", str(scripts / "manage"), action], env=env,
                              capture_output=True, text=True)
    result = call("install")
    assert (result.returncode != 0) == fail_health, result.stderr
    assert (base / "config.json").read_bytes() == legacy.read_bytes()
    if not fail_health:
        assert (state / (NEW + ".running")).exists()
        assert not (state / (OLD + ".running")).exists()
        assert (state / (OLD + ".disabled")).exists()
        assert call("install").returncode == 0
        assert call("restore").returncode == 0
    assert (state / (OLD + ".running")).exists()
    assert not (state / (OLD + ".disabled")).exists()
    assert not (state / (NEW + ".running")).exists()
    assert not (agents / (NEW + ".plist")).exists()


if __name__ == "__main__":
    for failure in (False, True):
        with tempfile.TemporaryDirectory() as root:
            scenario(Path(root), failure)
    print("Verified takeover, repeated install, restore and failed health-check rollback.")
