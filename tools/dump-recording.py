"""TEMPORARY, to be removed before merging: prints what a test run recorded
into the log as base64, screenshots first made smaller. The CI log is the one
thing a cloud session can read back from a run."""
import base64
import json
import os
import pathlib
import subprocess
import sys

variant = sys.argv[1]
temp = pathlib.Path(os.environ["RUNNER_TEMP"])
out = temp / f"attachments-{variant}"
for prepared in (False, True):
    # Some versions of the tool want the folder to be there, some make it.
    if prepared:
        out.mkdir(parents=True, exist_ok=True)
    done = subprocess.run(
        ["xcrun", "xcresulttool", "export", "attachments",
         "--path", str(temp / f"{variant}.xcresult"), "--output-path", str(out)],
        check=False,
    )
    if done.returncode == 0:
        break
else:
    sys.exit("could not export the attachments")


def emit(name, data):
    print(f"@@FILE {variant} {name} {len(data)}")
    print(base64.encodebytes(data).decode().rstrip())
    print("@@END", flush=True)


manifest = json.loads((out / "manifest.json").read_text())
kept = []
for test in manifest:
    ours = "Session" in test.get("testIdentifier", "")
    wanted = []
    for attachment in test["attachments"]:
        name = attachment["suggestedHumanReadableName"]
        # Our own pictures and logs, and Xcode's film of our keyboard.
        if name.startswith("rec-") or (ours and name.startswith("Screen Recording")):
            wanted.append(attachment)
    kept.append({**test, "attachments": wanted})
emit("manifest.json", json.dumps(kept, ensure_ascii=False).encode())
# What this run measured of the system's US space bar, for the run after it:
# xcodebuild hands TEST_RUNNER_US_BAR to the tests as US_BAR.
for test in kept:
    for attachment in test["attachments"]:
        path = out / attachment["exportedFileName"]
        if path.suffix != ".txt" or "1SystemUS" not in test.get("testIdentifier", ""):
            continue
        for line in path.read_text().splitlines():
            if line.startswith("usbar\t") and os.environ.get("GITHUB_ENV"):
                with open(os.environ["GITHUB_ENV"], "a") as env:
                    env.write(f"TEST_RUNNER_US_BAR={line.split(chr(9))[1]}\n")
for test in kept:
    for attachment in test["attachments"]:
        path = out / attachment["exportedFileName"]
        if path.suffix.lower() in (".png", ".jpg", ".jpeg", ".heic"):
            small = temp / f"{variant}-{path.stem}.jpg"
            subprocess.run(
                ["sips", "-Z", "1748", "-s", "format", "jpeg", "-s", "formatOptions", "70",
                 str(path), "--out", str(small)],
                check=True, stdout=subprocess.DEVNULL,
            )
            emit(path.stem + ".jpg", small.read_bytes())
        else:
            emit(path.name, path.read_bytes())
