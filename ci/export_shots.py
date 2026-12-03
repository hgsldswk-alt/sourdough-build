"""Export the named XCTest attachments from an xcresult bundle."""
import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

LANGUAGES = ("en", "zh-Hans", "zh-Hant", "ja")
SCREENS = ("01-home", "02-schedule", "03-recipes", "04-adjust", "05-share")
EXPECTED = {f"store-{language}-{screen}" for language in LANGUAGES for screen in SCREENS} | {"paid-01-paywall"}
SHOT_NAME = re.compile(r"^(store-(?:zh-Hans|zh-Hant|en|ja)-\d{2}-[a-z-]+|paid-01-paywall)(?=[_.]|$)")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("result", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--require-store", action="store_true")
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)

    exported = set()
    with tempfile.TemporaryDirectory(prefix="xcresult-", dir=args.output) as temp:
        raw = Path(temp) / "attachments"
        subprocess.run(["xcrun", "xcresulttool", "export", "attachments", "--path", str(args.result),
                        "--output-path", str(raw)], check=True)
        manifest = raw / "manifest.json"
        if manifest.is_file():
            for test in json.loads(manifest.read_text(encoding="utf-8")):
                for attachment in test["attachments"]:
                    match = SHOT_NAME.match(attachment.get("suggestedHumanReadableName", ""))
                    source = raw / attachment["exportedFileName"]
                    if match and match[1] in EXPECTED and source.suffix.lower() == ".png" and source.is_file():
                        shutil.copy2(source, args.output / (match[1] + ".png"))
                        exported.add(match[1])

    missing = EXPECTED - exported
    if args.require_store and missing:
        parser.exit(1, "Missing screenshot attachments: " + ", ".join(sorted(missing)) + "\n")
    print(f"Exported {len(exported)} named screenshots to {args.output}")


if __name__ == "__main__":
    main()
