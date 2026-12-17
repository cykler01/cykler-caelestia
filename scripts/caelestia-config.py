#!/usr/bin/env python3
"""Export and import ~/.config/caelestia as a .tar.gz archive.

Used by Nexus -> Configs (services/ConfigTransfer.qml). The archive keeps the
caelestia/ folder at its root, so the same file can also be restored by the
Caelestia restore points in scripts/caelestia-updater.py.
"""

import json
import os
import shutil
import sys
import tarfile
import tempfile
from datetime import datetime
from pathlib import Path

SECRET_FILES = {"spicylyrics.key"}


def config_dir() -> Path:
    return Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config") / "caelestia"


def state_dir() -> Path:
    return Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state") / "caelestia"


def archive_filter(info: tarfile.TarInfo) -> tarfile.TarInfo | None:
    if info.name.rsplit("/", 1)[-1] in SECRET_FILES:
        return None
    return info


def write_archive(target: Path) -> Path:
    source = config_dir()
    if not source.is_dir():
        raise RuntimeError(f"Config folder does not exist: {source}")

    target = target.expanduser()
    if target.is_dir():
        stamp = datetime.now().strftime("%Y%m%d-%H%M%S")
        base = target / f"caelestia-config-{stamp}"
        target = base.with_suffix(".tar.gz")
        suffix = 1
        while target.exists():
            target = target.with_name(f"{base.name}-{suffix}.tar.gz")
            suffix += 1
    elif not target.parent.is_dir():
        raise RuntimeError(f"Folder does not exist: {target.parent}")
    elif target.exists():
        raise RuntimeError(f"File already exists: {target}")

    resolved_source = source.resolve()
    resolved_target = target.resolve()
    if resolved_target == resolved_source or resolved_source in resolved_target.parents:
        raise RuntimeError("The archive cannot be saved inside the config folder")

    with tarfile.open(target, "w:gz") as tar:
        tar.add(source, arcname="caelestia", filter=archive_filter)
    return target


def strip_secrets(payload: Path) -> None:
    for child in payload.rglob("*"):
        if child.name in SECRET_FILES and (child.is_file() or child.is_symlink()):
            child.unlink()


def validate_json(payload: Path) -> None:
    for path in payload.rglob("*.json"):
        try:
            json.loads(path.read_text(encoding="utf-8"))
        except Exception as exc:
            relative = path.relative_to(payload)
            raise RuntimeError(f"Invalid JSON in {relative}: {exc}") from exc


def resolve_payload(root: Path) -> Path:
    if (root / "caelestia").is_dir():
        payload = root / "caelestia"
    elif (root / "shell.json").is_file() or (root / "shell-tokens.json").is_file() or (root / "monitors").is_dir():
        payload = root
    else:
        dirs = [p for p in root.iterdir() if p.is_dir()]
        if len(dirs) == 1 and ((dirs[0] / "shell.json").is_file() or (dirs[0] / "shell-tokens.json").is_file()):
            payload = dirs[0]
        else:
            raise RuntimeError("Archive does not contain a Caelestia shell config")

    if not any(payload.iterdir()):
        raise RuntimeError("Archive contains an empty config")
    return payload


def backup_current() -> Path | None:
    source = config_dir()
    if not source.is_dir():
        return None

    backup_dir = state_dir() / "backups"
    backup_dir.mkdir(parents=True, exist_ok=True)
    stamp = datetime.now().strftime("%Y%m%d-%H%M%S")
    backup = backup_dir / f"caelestia-config-{stamp}.tar.gz"
    suffix = 1
    while backup.exists():
        backup = backup_dir / f"caelestia-config-{stamp}-{suffix}.tar.gz"
        suffix += 1

    with tarfile.open(backup, "w:gz") as tar:
        tar.add(source, arcname="caelestia", filter=archive_filter)
    return backup


def import_archive(archive_arg: str) -> tuple[Path, Path | None]:
    archive = Path(archive_arg).expanduser()
    if not archive.is_file():
        raise RuntimeError(f"Archive does not exist: {archive}")

    target = config_dir()
    parent = target.parent
    parent.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory(prefix="caelestia-config-import-") as tmp:
        root = Path(tmp)
        try:
            with tarfile.open(archive, "r:*") as tar:
                tar.extractall(path=root, filter="data")
        except (tarfile.TarError, OSError) as exc:
            raise RuntimeError(f"Could not read archive: {exc}") from exc

        payload = resolve_payload(root)
        strip_secrets(payload)
        validate_json(payload)

        backup = backup_current()
        stamp = f"{datetime.now().strftime('%Y%m%d-%H%M%S')}-{os.getpid()}"
        staged_new = parent / f".caelestia-import-new-{stamp}"
        staged_old = parent / f".caelestia-import-old-{stamp}"
        if staged_new.exists():
            shutil.rmtree(staged_new)
        if staged_old.exists():
            shutil.rmtree(staged_old)

        moved_old = False
        try:
            shutil.copytree(payload, staged_new, symlinks=True)

            # Keep the local API key file rather than taking one from the archive
            if target.is_dir():
                for name in SECRET_FILES:
                    source_key = target / name
                    target_key = staged_new / name
                    if target_key.exists() or target_key.is_symlink():
                        target_key.unlink()
                    if source_key.is_file():
                        shutil.copy2(source_key, target_key)

            if target.exists() or target.is_symlink():
                target.rename(staged_old)
                moved_old = True
            staged_new.rename(target)
        except Exception:
            if target.exists() and not moved_old:
                shutil.rmtree(target, ignore_errors=True)
            if moved_old and staged_old.exists() and not target.exists():
                staged_old.rename(target)
            raise
        finally:
            if staged_new.exists():
                shutil.rmtree(staged_new, ignore_errors=True)
            if moved_old and staged_old.exists():
                shutil.rmtree(staged_old, ignore_errors=True)

    return archive, backup


def main(argv: list[str]) -> int:
    try:
        if len(argv) >= 3 and argv[1] == "export":
            target = write_archive(Path(argv[2]))
            print(f"EXPORTED:{target}", flush=True)
            return 0

        if len(argv) >= 3 and argv[1] == "import":
            archive, backup = import_archive(argv[2])
            if backup:
                print(f"BACKUP:{backup}", flush=True)
            print(f"IMPORTED:{archive}", flush=True)
            return 0

        print("Usage: caelestia-config.py export <folder|file> | import <archive>", file=sys.stderr)
        return 2
    except Exception as exc:
        print(f"ERROR:{exc}", flush=True)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
