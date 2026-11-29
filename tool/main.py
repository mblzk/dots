import sys
from pathlib import Path

# python3 -I does not put the script directory on sys.path.
sys.path.insert(0, str(Path(__file__).resolve().parent))

from dots.cli import main  # noqa: E402

if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
