#!/usr/bin/env python3
"""Reject Date comparison imports missing from early 27.2 beta runtimes."""

import argparse
from pathlib import Path
import subprocess
import sys


# These operators are back-deployed only before 27.2. Early 27.2 betas pass
# the version check but do not export them, so a weak import can call address 0.
UNSUPPORTED_SYMBOLS = {
    "_$s10Foundation4DateV2geoiySbAC_ACtFZ": "Date.>=",
    "_$s10Foundation4DateV2leoiySbAC_ACtFZ": "Date.<=",
}
MACH_O_MAGICS = {
    b"\xfe\xed\xfa\xce", b"\xce\xfa\xed\xfe",
    b"\xfe\xed\xfa\xcf", b"\xcf\xfa\xed\xfe",
    b"\xca\xfe\xba\xbe", b"\xbe\xba\xfe\xca",
    b"\xca\xfe\xba\xbf", b"\xbf\xba\xfe\xca",
}


def binaries_at(path):
    """Include Debug dylibs and nested package frameworks, not just app shims."""
    if not path.exists():
        raise ValueError(f"Missing bundle or executable: {path}")
    candidates = [path] if path.is_file() else sorted(path.rglob("*"))
    binaries = []
    seen = set()
    for candidate in candidates:
        if not candidate.is_file():
            continue
        resolved = candidate.resolve()
        if resolved in seen:
            continue
        seen.add(resolved)
        with candidate.open("rb") as handle:
            if handle.read(4) in MACH_O_MAGICS:
                binaries.append(candidate)
    if not binaries:
        raise ValueError(f"No Mach-O executable found: {path}")
    return binaries


def unsupported_symbols(output):
    # nm prints architecture headings for universal files; match only complete
    # symbol tokens rather than a substring in a heading or another symbol.
    return set(output.split()).intersection(UNSUPPORTED_SYMBOLS)


def verify(paths):
    checked = set()
    violations = []
    for path in paths:
        for binary in binaries_at(path):
            resolved = binary.resolve()
            if resolved in checked:
                continue
            result = subprocess.run(
                ["xcrun", "nm", "-u", str(binary)],
                check=True, capture_output=True, text=True,
            )
            checked.add(resolved)
            for symbol in sorted(unsupported_symbols(result.stdout)):
                violations.append((binary, UNSUPPORTED_SYMBOLS[symbol]))
    if violations:
        for binary, operator in violations:
            print(f"Unsupported Foundation {operator} import: {binary}", file=sys.stderr)
        print(
            "Compare Date.timeIntervalSinceReferenceDate values instead of direct "
            "Date >= or <= calls. Early 27.2 beta runtimes lack these symbols.",
            file=sys.stderr,
        )
        return 1
    print(f"Verified Date runtime compatibility imports in {len(checked)} Mach-O binaries.")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("paths", nargs="+", type=Path, help="Built app/extension bundles or Mach-O files")
    args = parser.parse_args()
    try:
        return verify(args.paths)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f"Date runtime compatibility check failed: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
