"""Stage the isolated API 35 project from verified local files. Never touch an AVD."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
LIB = REPO / 'work/bt-radio/lib'
LAB = REPO / 'work/relay'
DEST = LAB / 'unsigned'
PYTHON = Path('src/main/python')


def verify(test: bool, why: str) -> None:
    if not test:
        raise RuntimeError(why)


def files(path: Path) -> list[Path]:
    paths = path.rglob('*') if path.is_dir() else (path,)
    return sorted((p for p in paths if p.is_file() and '__pycache__' not in p.parts),
                  key=lambda p: p.as_posix())


def wheel_hashes() -> dict[str, str]:
    wheels = LAB / 'wheels'
    return {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in files(wheels)
            if p.parent == wheels and p.suffix == '.whl'}


def dependencies() -> dict[Path, Path]:
    locked = json.loads((HERE / 'dependencies.json').read_text(encoding='utf8'))
    verify(wheel_hashes() == locked['wheels'], 'Use the four pinned Android wheels in work/relay/wheels')
    staged = {}
    for name, expected in locked['python'].items():
        verify(Path(name).name == name and name not in ('', '.', '..'), 'Unexpected dependency')
        digest = hashlib.sha256()
        for path in files(LIB / name):
            relative = path.relative_to(LIB)
            verify(path.resolve().is_relative_to(LIB.resolve()), 'Unexpected library path')
            digest.update(relative.as_posix().encode() + b'\0' + hashlib.sha256(path.read_bytes()).digest())
            staged[PYTHON / relative] = path
        verify(digest.hexdigest() == expected, f'Check the local Python package {name}')
    return staged


def prepare() -> None:
    sources = HERE / 'app'
    wanted = dependencies()
    for path in [sources / f for f in ('build.gradle', 'gradle.properties', 'settings.gradle')] + files(sources / 'src'):
        relative = path.relative_to(sources)
        verify(relative not in wanted and path.suffix in {'.py','.java','.xml','.gradle','.properties'}, 'Unexpected source')
        wanted[relative] = path
    verify(DEST.resolve() == DEST and DEST.is_relative_to(REPO), 'Unexpected staging path')
    if DEST.exists():
        verify((DEST / '.relay-stage').is_file(), 'Staging directory belongs to another project')
        unexpected = {p.relative_to(DEST) for p in files(DEST / 'src')} - wanted.keys()
        verify(not unexpected, 'Unrecognized files in staged source')
    else:
        DEST.mkdir()
        (DEST / '.relay-stage').touch(exist_ok=False)
    for relative, path in wanted.items():
        target = DEST / relative
        verify(target.resolve() == target, 'Redirected staging file')
        target.parent.mkdir(exist_ok=True, parents=True)
        content = path.read_bytes()
        if not target.exists() or target.read_bytes() != content:
            target.write_bytes(content)
    print(f'Verified and staged {len(wanted)} files for the unsigned emulator build.')


if __name__ == '__main__':
    prepare()
