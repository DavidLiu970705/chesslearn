"""Builds assets/puzzles/puzzles.csv.gz from the Lichess puzzle database (CC0).

Reads the decompressed CSV on stdin:
    zstd -dc lichess_db_puzzle.csv.zst | python3 tool/build_puzzle_pack.py

Keeps well-tested, popular puzzles and samples an even number per 100-point
rating band, so timed modes can ramp difficulty smoothly from ~400 to ~3000.
Output columns: id,fen,moves,rating,themes
(fen/moves are in Lichess' format: the first move is the opponent's.)
"""
import csv
import os
import gzip
import random
import sys

PER_BAND = int(sys.argv[1]) if len(sys.argv) > 1 else 800
random.seed(20261209)

bands = {}  # band -> (seen, reservoir)
reader = csv.reader(sys.stdin)
header = next(reader)
idx = {name: i for i, name in enumerate(header)}
for row in reader:
    try:
        rating = int(row[idx["Rating"]])
        rd = int(row[idx["RatingDeviation"]])
        pop = int(row[idx["Popularity"]])
        plays = int(row[idx["NbPlays"]])
    except (ValueError, IndexError):
        continue
    if rd > 90 or pop < 80 or plays < 300:
        continue
    band = max(4, min(30, rating // 100))
    seen, res = bands.setdefault(band, [0, []])
    item = (row[idx["PuzzleId"]], row[idx["FEN"]], row[idx["Moves"]], rating, row[idx["Themes"]])
    bands[band][0] += 1
    seen += 1
    if len(res) < PER_BAND:
        res.append(item)
    else:
        j = random.randrange(seen)
        if j < PER_BAND:
            res[j] = item

os.makedirs("assets/puzzles", exist_ok=True)
out = [p for b in sorted(bands) for p in bands[b][1]]
out.sort(key=lambda p: p[3])
with gzip.open("assets/puzzles/puzzles.csv.gz", "wt", encoding="utf-8", newline="") as f:
    w = csv.writer(f)
    w.writerow(["id", "fen", "moves", "rating", "themes"])
    w.writerows(out)
print(f"wrote {len(out)} puzzles in {len(bands)} bands", file=sys.stderr)
