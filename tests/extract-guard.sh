#!/bin/sh
# extract-guard.sh: print the source guard script (ozo-znap-and-zhip-guard)
# exactly as README.md gives it to operators, so the tests test the
# documented text and not a copy of it. The guard is the first fenced code
# block after the line "<!-- ozo-znap-and-zhip-guard: ... -->"; the block's
# list indentation (the indentation of its opening fence) is removed.
#
# Usage: sh tests/extract-guard.sh [README.md] > guard
# Exit status: 0 if a non-empty guard was printed, 1 otherwise.

set -eu

README="${1:-$(dirname -- "$0")/../README.md}"

awk '
    /<!-- ozo-znap-and-zhip-guard:/ { marker = 1; next }
    marker && !inblock && /^[ \t]*```/ {
        match($0, /^[ \t]*/)
        indent = RLENGTH
        inblock = 1
        next
    }
    inblock && /^[ \t]*```[ \t]*$/ { found = 1; exit }
    inblock { print substr($0, indent + 1); lines++ }
    END { exit (found && lines > 0) ? 0 : 1 }
' "${README}"
