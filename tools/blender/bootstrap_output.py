"""Keep generated prototype assets away from their working copies."""

from pathlib import Path
import sys


def new_output_directory():
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if len(args) != 1:
        raise ValueError("Supply a new output directory after --")
    output = Path(args[0]).resolve()
    output.mkdir(parents=True)
    return output
