"""TEMPORARY, to be removed before merging: prints a test run's attachments
into the log as base64, screenshots first made smaller. The CI log is the one
thing a cloud session can read back from a run."""
import base64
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
print("exported:", len(list(out.iterdir())), "files", flush=True)


def emit(name, data):
    print(f"@@FILE {variant} {name} {len(data)}")
    print(base64.encodebytes(data).decode().rstrip())
    print("@@END", flush=True)


for path in sorted(out.iterdir()):
    if path.suffix.lower() in (".png", ".jpg", ".jpeg", ".heic"):
        small = temp / f"{variant}-{path.stem}.jpg"
        subprocess.run(
            ["sips", "-Z", "1748", "-s", "format", "jpeg", "-s", "formatOptions", "70",
             str(path), "--out", str(small)],
            check=True, stdout=subprocess.DEVNULL,
        )
        emit(path.stem + ".jpg", small.read_bytes())
    elif path.is_file():
        emit(path.name, path.read_bytes())
