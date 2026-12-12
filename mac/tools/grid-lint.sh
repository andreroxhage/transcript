#!/bin/zsh
# Flags spacing numbers off the 4 pt grid, views nudged with offset or position, and colors in hex outside the token files.
# Usage: tools/grid-lint.sh [folder]      (default: Sources)
# Allowed numbers: 0, 1, 2, and multiples of 4. Better: a token (Space.lg, theme.radius.md).
# The token files (Theme.swift, Grid.swift, and a design kit's Tokens.swift) are skipped.
# Silence one line with a reason: // grid: ok <why>
# A file that starts with `// grid: boards` (in its first 10 lines) is built from the Instrument's boards, whose measures are not on
# a 4 pt grid: mac/tools/board.sh checks its places to 1 pt against the board, so here only its hex colors are checked.
set -euo pipefail
dir=${1:-${0:A:h:h}/Sources}
find "$dir" -name '*.swift' -not -name 'Theme.swift' -not -name 'Grid.swift' -not -name 'Tokens.swift' -print0 | xargs -0 perl -ne '
  BEGIN { $count = 0 }
  $boards = 1 if $. <= 10 && m{^// grid: boards};
  if (!/grid: ok/) {
    my @bad;
    while (!$boards && (/(?:\.padding\((?:\.\w+|\[[^\]]*\])?,?\s*|spacing:\s*|(?:min|max|ideal)?(?:[Ww]idth|[Hh]eight):\s*|cornerRadius:\s*)(-?\d+(?:\.\d+)?)\b/g)) {
      my $n = $1;
      push @bad, $n unless $n == 0 || $n == 1 || $n == 2 || ($n == int($n) && $n % 4 == 0);
    }
    push @bad, "offset" if !$boards && /\.offset\(/;
    push @bad, "position" if !$boards && /\.position\(/;
    push @bad, "a color in hex" if /0x[0-9A-Fa-f]{6}\b/ && $ARGV !~ m{UI/(Paper|Theme|Instrument)\.swift$};
    if (@bad) { $count++; my $l = $_; $l =~ s/^\s+//; print "$ARGV:$.: off grid (", join(", ", @bad), "): $l"; }
  }
  if (eof) { close ARGV; $boards = 0 }
  END { if ($count) { print "FAIL grid-lint: $count lines off the grid\n"; exit 1 } print "PASS grid-lint\n" }'
