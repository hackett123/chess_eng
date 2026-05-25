# Move Evaluation Heuristics

## Overview

When the engine leaves the opening book, it needs to decide which move to play. It does this in two stages:

**Stage 1 — Candidate filtering (heuristics)**
Before searching anything deeply, the engine scores every legal move using a set of fast heuristics and discards the ones that look clearly unpromising. This is the `Heuristics` module (`app/heuristics.rb`). The result is a shorter, better-ordered list of candidates.

**Stage 2 — Minimax search (evaluator)**
The filtered, ordered candidates are fed into a minimax search with alpha-beta pruning (`app/evaluator.rb`). The engine plays out every candidate several moves deep, assumes both sides play optimally, and picks the move that leads to the best position at the end of the search.

The two stages are complementary: heuristics are shallow and fast (they look at the current position only), while minimax is slow but exact (it looks ahead). Heuristics make minimax tractable by reducing the number of branches it has to explore and by putting the most promising moves first — which lets alpha-beta pruning cut more branches early.

---

## Stage 1: Heuristic Candidate Scoring

### How scoring works

Every legal move is scored by calling all 16 heuristics and summing the results. Scores are in centipawn-scale units from the moving side's perspective — positive means the move looks good, negative means it looks bad.

```
score(move) = h1 + h2 + h3 + ... + h16
```

After scoring, the moves are sorted best-first (with a random tiebreaker within equal-score groups so the engine varies its play). Moves with a positive score are kept; moves with a zero or negative score are discarded. If fewer than 10 positive-score moves exist, enough low-scoring moves are added back to maintain a minimum search width of 10 candidates. This floor prevents the engine from becoming blind in quiet positions where no move has an obvious signal.

---

## The 16 Heuristics

### 1. Heatmap (`h_heatmap`) — weight: `heat × 5`

The heatmap is a pre-computed table showing how many pieces from either side can legally move to each square in the current position. A square with high heat is actively contested; a square with zero heat is irrelevant to the current struggle.

Each candidate move is scored by the heat of its destination square, multiplied by 5. This means the engine naturally gravitates toward squares that both sides care about and filters out "waiting" moves like `a3` in a tense middlegame, where neither side has any pieces pointing at the a3 square.

The heatmap is computed once before scoring begins, by generating all legal moves for both sides (without the check-filter, for speed) and counting destination square appearances.

---

### 2. Material Gain (`h_material_gain`) — weight: `±centipawns`

If a move is a capture, this heuristic computes `victim_value − attacker_value` using standard piece values (pawn=100, knight=320, bishop=330, rook=500, queen=900).

A positive result means the engine wins material on this move (e.g. pawn takes queen = +800). A negative result means it's sacrificing material. This is the classical MVV-LVA heuristic (Most Valuable Victim, Least Valuable Attacker) and it dominates the score whenever a capture is on the table. The minimax search will later verify whether the sacrifice is sound, but this heuristic ensures captures are always explored before quiet moves.

---

### 3. Avoids Hanging (`h_avoids_hanging`) — weight: `-piece_value`

This heuristic simulates the move and checks whether the destination square is attacked by the opponent afterward. If it is, the moving piece is being left en prise (hanging), and the heuristic subtracts the full value of the moving piece from the score.

A queen blunder (leaving the queen where it can be taken for free) costs −900, discouraging the move strongly. A pawn left hanging costs only −100, which may still be outweighed by other factors. This heuristic prevents the engine from wandering into obvious material loss without some compensating benefit.

---

### 4. Gives Check (`h_gives_check`) — weight: `+60`

This heuristic simulates the move and tests whether the opponent's king is in check afterward. A checking move scores +60.

Checks are high-priority for two reasons. First, they force the opponent to respond to the threat immediately, limiting their options. Second, a sequence of checks can lead to checkmate or win material. The bonus of 60 is intentionally high — comparable to a small positional advantage — so checking moves are reliably explored before passive alternatives.

---

### 5. Center Control (`h_center_control`) — weight: `+30` or `+15`

Moves to the four central squares (d4, d5, e4, e5) score +30. Moves to the extended center (c3–f3, c4–f4, c5–f5, c6–f6) score +15. All other destinations score 0.

Control of the center is a foundational principle of chess: pieces in the center have more mobility and exert influence over a larger area of the board. This heuristic encodes that principle directly. In conjunction with the heatmap, it ensures the engine prioritizes central fights over flank activity in positions where the center is open and contested.

---

### 6. Development (`h_development`) — weight: `+25` for minor pieces, `+10` for rooks

In the middlegame (when more than 20 pieces remain), a bonus is awarded for moving pieces off their starting rank (rank 1 for white, rank 8 for black). Knights and bishops receive +25; rooks receive +10. Pawns and the queen are excluded.

This heuristic encodes the opening principle of developing pieces before starting active operations. An undeveloped knight on b1 does nothing; the same knight on c3 or f3 controls the center and supports attacks. The heuristic switches off in the endgame (≤20 pieces) because "development" is no longer a meaningful concept once pieces are already active.

---

### 7. Promotion Push (`h_promotion_push`) — weight: `+30` to `+900`

For pawn moves, this heuristic scores based on how close the pawn gets to its promotion rank.

| Distance from promotion | Bonus |
|---|---|
| 1 rank away (7th rank for white) | +120 |
| 2 ranks away | +60 |
| 3 ranks away | +30 |
| Promotion square (8th rank) | +900 |

A pawn reaching the promotion square gets +900 — matching a queen's value — because promotion immediately changes the material balance. The graduated bonus for earlier ranks reflects that advanced pawns are latent threats that become exponentially more dangerous as they approach the back rank.

---

### 8. Castle (`h_castle`) — weight: `+70`

Castling moves (`O-O` and `O-O-O`) always score +70.

Castling achieves two things simultaneously: it tucks the king away from the center (where it is vulnerable in the middlegame) and activates a rook by connecting it toward the center. The bonus of 70 is large enough that the engine will castle when it has the opportunity, unless a more forcing continuation (a capture, check, or promotion) takes priority.

---

### 9. King Attack (`h_king_attack`) — weight: `+20`

This heuristic finds the opponent's king and identifies all squares in the 3×3 zone around it. If the candidate move lands in that zone, it scores +20.

Moves near the opponent's king are inherently threatening because they reduce the king's available escape squares and set up potential mating nets. This heuristic is intentionally modest (+20) — it nudges the engine toward aggressive play without overriding concrete tactical considerations like material gain or check.

---

### 10. Trade When Ahead (`h_trade_when_ahead`) — weight: `+25`

When the moving side is ahead in material by more than 150 centipawns (about 1.5 pawns), captures score an additional +25.

The logic is the principle of simplification: when you are winning, trading pieces reduces the opponent's counterplay and converts the material advantage into a winning endgame. The bonus is small so it only tips decisions that are otherwise close — it does not encourage bad trades, just reinforces sensible exchanges when the position allows.

---

### 11. Outpost (`h_outpost`) — weight: `+35`

This heuristic awards +35 for moving a knight or bishop to a square in the opponent's half of the board (rank 5–8 for white, rank 1–4 for black) that no enemy pawn can attack.

An outpost is a stable advanced position for a minor piece. A knight on d5 that cannot be chased away by a pawn is often the dominant piece on the board. The heuristic checks the two pawn-attack diagonals from the destination square and only awards the bonus if neither is occupied by an enemy pawn. It does not apply to rooks or queens because those pieces are not typically described as occupying outposts.

---

### 12. Open File (`h_open_file`) — weight: `+30`

Rook moves to a file that contains no pawns of either side score +30.

A rook on an open file has unobstructed lines along the entire file, making it actively dangerous. A rook blocked by pawns contributes much less. This heuristic encourages the engine to place rooks on open files as they appear — a standard strategic motif in most openings and middlegames.

---

### 13. Knight Fork (`h_knight_fork`) — weight: `+55`

After a knight move, the heuristic checks how many opponent pieces occupy squares the knight can reach from its new position (using the 8 standard L-shaped offsets). If it attacks two or more, it scores +55.

A knight fork is one of the most decisive tactical motifs in chess: because the knight jumps over pieces, both attacked pieces are threatened simultaneously and the opponent can usually save only one. The bonus of 55 makes fork opportunities a high priority, sitting above most positional considerations. This heuristic applies only to knights — bishops, rooks, and queens can fork too, but detecting those requires more complex geometry and is partially covered by the minimax search.

---

### 14. Passed Pawn (`h_passed_pawn`) — weight: `+25`

For pawn moves, this heuristic checks whether the destination is a passed pawn position: no enemy pawn exists on the same file or either adjacent file ahead of the destination rank.

A passed pawn has a clear path to promotion and is one of the most valuable long-term assets in chess, particularly in endgames. The bonus of 25 is modest because the minimax search will naturally reward passed pawn positions through the promotion-push heuristic and the leaf-node evaluation. This heuristic primarily ensures that pawn advances creating or maintaining a passed pawn are prioritized during candidate ordering.

---

### 15. Safe Square (`h_safe_square`) — weight: `+10` or `-10`

Every candidate move receives a small bonus (+10) if the destination square is not currently attacked by any opponent piece, and a small penalty (−10) if it is.

This is the lightest heuristic — it exists as a tiebreaker to prefer landing on safe squares when all other factors are equal. On its own it rarely determines the outcome, but it nudges the engine away from casually moving onto attacked squares when a safe alternative exists. Note that the avoids-hanging heuristic applies a much stronger penalty when the piece actually hangs; this heuristic applies even when the piece is defended.

---

### 16. Seventh Rank (`h_seventh_rank`) — weight: `+40`

Any piece moving to the 7th rank (rank 2 for black) scores +40.

A rook or queen on the seventh rank is a classic winning device: it attacks all enemy pawns still on their starting rank, cuts off the opponent's king, and often sets up back-rank mating threats. Bishops, knights, and advanced pawns on the seventh rank are also very dangerous. The bonus is applied to all piece types because any piece that reaches the 7th rank in a middlegame or endgame is almost certainly in an extremely active position.

---

## Stage 2: Minimax with Alpha-Beta Pruning

After the heuristics reduce and order the candidates, minimax searches each one to a fixed depth and returns the move with the best guaranteed outcome.

### How minimax works

Minimax models a game as a tree. At each node, one side makes a move; at the next node, the other side responds; and so on until the search reaches the maximum depth. At leaf nodes (the bottom of the tree), the position is evaluated statically by counting material: each white piece adds its centipawn value, each black piece subtracts it. The score is always from white's perspective — positive means white is better, negative means black is better.

White wants to maximize this score; black wants to minimize it. Minimax propagates the leaf scores back up the tree: at white's turn, it picks the child with the highest score; at black's turn, it picks the child with the lowest. The result is the score that both sides can force assuming perfect play from both.

### Alpha-beta pruning

Alpha-beta pruning eliminates branches that cannot possibly affect the final decision. Two values are tracked through the recursion:

- **Alpha**: the best score white has found so far (any branch that gives white less than this can be skipped)
- **Beta**: the best score black has found so far (any branch that gives black more than this can be skipped)

When beta ≤ alpha at any node, the subtree is abandoned. In the best case (when the move ordering is good), alpha-beta reduces the effective branching factor from `b` to roughly `√b`, making a 3-ply search behave like a 6-ply search. Good move ordering — provided by the heuristics — is what makes this work: if the best move is explored first, most subsequent branches are pruned immediately.

### Dynamic depth

The search depth adapts to how many pieces remain on the board:

| Pieces remaining | Total plies searched | Phase |
|---|---|---|
| > 20 | 3 | Opening / middlegame |
| 13–20 | 4 | Late middlegame |
| ≤ 12 | 5 | Endgame |

Fewer pieces means a lower branching factor. The same time budget that gives 3 plies in a complex middlegame (30+ legal moves per position) gives 5 plies in an endgame (10–15 legal moves). This lets the engine find checkmate sequences and pawn promotion plans that would be invisible at fixed depth 3.

### Terminal positions

At depth 0, the position is evaluated statically (material count). If the search reaches a position with no legal moves before depth 0, it checks whether the king is in check: if yes, the result is checkmate (scored as ±100,000 centipawns, dominating all material considerations); if no, the result is stalemate (scored as 0, a draw).

### The role of heuristics inside minimax

The heuristics run only at the root of the search (in `best_move`), not inside minimax. Inside the search tree, all legal moves are considered in the order the move generator produces them. This is where future work could improve the engine further: applying a lightweight version of heuristic ordering at each internal node would let alpha-beta prune even more branches, effectively extending the search depth without increasing computation time.
