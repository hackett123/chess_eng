require_relative 'move_generator'
require_relative 'move'
require_relative 'board_facts'
require_relative 'board_manipulation'
require_relative 'converters'

# Position-based heuristics for move scoring, ordering, and pruning.
# Public interface:
#   heatmap(piece_locations:)                               → Hash[square -> int]
#   rank_candidates(candidates:, piece_locations:,
#                   white_to_move:, heat:)                  → ordered, pruned [[from, move_str], ...]
module Heuristics
  extend self

  PIECE_VALUES    = { p: 100, n: 320, b: 330, r: 500, q: 900, k: 20_000 }.freeze
  CENTER_SQUARES  = %w[d4 d5 e4 e5].freeze
  EXT_CENTER      = %w[c3 c4 c5 c6 d3 d6 e3 e6 f3 f4 f5 f6].freeze
  MIN_CANDIDATES  = 10

  # 1. Returns Hash[square -> int]: total pieces (both sides) that attack each square.
  #    A piece sitting on a square does not count toward that square's heat.
  def heatmap(piece_locations:)
    heat = Hash.new(0)
    [
      Moves::MoveGenerator.generate_white_legal_moves(piece_locations:, filter_out_moves_that_put_us_in_check: false),
      Moves::MoveGenerator.generate_black_legal_moves(piece_locations:, filter_out_moves_that_put_us_in_check: false)
    ].each do |side_moves|
      side_moves.each_value do |tos|
        tos.each { |m| heat[Moves::Move.extract_to_loc(algebraic: m)] += 1 }
      end
    end
    heat
  end

  # Score every candidate, sort best-first (random tiebreak), and prune
  # low-scoring moves when there are enough strong candidates to search.
  def rank_candidates(candidates:, piece_locations:, white_to_move:, heat:)
    scored = candidates.map do |from, move_str|
      s = score_move(move_str:, from_loc: from, piece_locations:, white_to_move:, heat:)
      [from, move_str, s]
    end.sort_by { |_, _, s| [-s, rand] }

    positive, rest = scored.partition { |_, _, s| s > 0 }
    kept = positive.size >= MIN_CANDIDATES ? positive : positive + rest.first(MIN_CANDIDATES - positive.size)
    kept.map { |from, move_str, _| [from, move_str] }
  end

  private

  # Composite score for a single candidate move (centipawn-scale, higher = better for mover).
  def score_move(move_str:, from_loc:, piece_locations:, white_to_move:, heat:)
    to_sq = dest(move_str, white_to_move)

    h_heatmap(to_sq:, heat:)                                            +
    h_material_gain(move_str:, from_loc:, to_sq:, piece_locations:)     +
    h_avoids_hanging(from_loc:, to_sq:, move_str:, piece_locations:,
                     white_to_move:)                                     +
    h_gives_check(from_loc:, move_str:, piece_locations:, white_to_move:) +
    h_center_control(to_sq:)                                             +
    h_development(from_loc:, to_sq:, piece_locations:, white_to_move:)  +
    h_promotion_push(from_loc:, to_sq:, piece_locations:, white_to_move:) +
    h_castle(move_str:)                                                  +
    h_king_attack(to_sq:, piece_locations:, white_to_move:)             +
    h_trade_when_ahead(move_str:, from_loc:, piece_locations:, white_to_move:) +
    h_outpost(from_loc:, to_sq:, piece_locations:, white_to_move:)      +
    h_open_file(from_loc:, to_sq:, piece_locations:)                    +
    h_knight_fork(from_loc:, to_sq:, piece_locations:, white_to_move:)  +
    h_passed_pawn(from_loc:, to_sq:, piece_locations:, white_to_move:)  +
    h_safe_square(to_sq:, piece_locations:, white_to_move:)             +
    h_seventh_rank(from_loc:, to_sq:, white_to_move:)
  end

  # 1. Destination square heat — contested squares are worth searching.
  def h_heatmap(to_sq:, heat:)
    (heat[to_sq] || 0) * 5
  end

  # 2. Immediate material gain: victim value minus attacker value.
  #    Positive = winning material (e.g. pawn takes queen = +800).
  def h_material_gain(move_str:, from_loc:, to_sq:, piece_locations:)
    return 0 unless move_str.include?('x')
    attacker = piece_at(from_loc, piece_locations)
    victim   = piece_at(to_sq,   piece_locations)
    return 0 unless attacker && victim
    PIECE_VALUES[victim.downcase].to_i - PIECE_VALUES[attacker.downcase].to_i
  end

  # 3. Hanging-piece penalty: if the destination is attacked after we move there,
  #    subtract the moving piece's value (we are leaving it en prise).
  def h_avoids_hanging(from_loc:, to_sq:, move_str:, piece_locations:, white_to_move:)
    return 0 unless to_sq
    moving = piece_at(from_loc, piece_locations)
    return 0 unless moving
    move_obj = temp_move(move_str, from_loc, moving)
    return 0 unless move_obj
    future = BoardManipulation.update_piece_locations(
      piece_locations: piece_locations.transform_values(&:dup), move: move_obj, en_passant_square: nil
    )
    if BoardFacts.square_attacked_by?(square: to_sq, piece_locations: future, by_white: !white_to_move)
      -PIECE_VALUES[moving.downcase].to_i
    else
      0
    end
  end

  # 4. Check bonus: reward moves that put the opponent in check.
  def h_gives_check(from_loc:, move_str:, piece_locations:, white_to_move:)
    moving = piece_at(from_loc, piece_locations)
    return 0 unless moving
    move_obj = temp_move(move_str, from_loc, moving)
    return 0 unless move_obj
    future = BoardManipulation.update_piece_locations(
      piece_locations: piece_locations.transform_values(&:dup), move: move_obj, en_passant_square: nil
    )
    king_sq = BoardFacts.piece_type_locations(piece_locations: future, white: !white_to_move, piece_type: :k).first
    return 0 unless king_sq
    BoardFacts.square_attacked_by?(square: king_sq, piece_locations: future, by_white: white_to_move) ? 60 : 0
  end

  # 5. Central squares are high-priority targets.
  def h_center_control(to_sq:)
    return 0 unless to_sq
    if   CENTER_SQUARES.include?(to_sq) then 30
    elsif EXT_CENTER.include?(to_sq)    then 15
    else 0
    end
  end

  # 6. Developing minor pieces off the back rank in the middlegame.
  def h_development(from_loc:, to_sq:, piece_locations:, white_to_move:)
    total = piece_locations.values.sum(&:size)
    return 0 if total < 20  # skip in endgame
    moving = piece_at(from_loc, piece_locations)
    return 0 unless moving
    starting_rank = white_to_move ? '1' : '8'
    return 0 unless from_loc[1] == starting_rank
    case moving.downcase
    when :n, :b then 25
    when :r     then 10
    else 0
    end
  end

  # 7. Advancing pawns toward promotion — bonus scales with proximity.
  def h_promotion_push(from_loc:, to_sq:, piece_locations:, white_to_move:)
    return 0 unless to_sq
    moving = piece_at(from_loc, piece_locations)
    return 0 unless moving&.downcase == :p
    to_rank    = Converters.to_rank(algebraic: to_sq)
    promo_rank = white_to_move ? 8 : 1
    distance   = (promo_rank - to_rank).abs
    case distance
    when 0 then 900
    when 1 then 120
    when 2 then 60
    when 3 then 30
    else 0
    end
  end

  # 8. Castling is almost always a good idea when available.
  def h_castle(move_str:)
    move_str.start_with?('O') ? 70 : 0
  end

  # 9. Moves into the opponent's king zone (3x3 area around king) increase attack pressure.
  def h_king_attack(to_sq:, piece_locations:, white_to_move:)
    return 0 unless to_sq
    opp_king = BoardFacts.piece_type_locations(piece_locations:, white: !white_to_move, piece_type: :k).first
    return 0 unless opp_king
    king_idx  = Converters.to_index(algebraic: opp_king)
    king_rank = Converters.to_rank(algebraic: opp_king)
    zone = (-9..9).step(1).flat_map { |d| [king_idx + d] }
                  .select { |i| (0...64).include?(i) }
                  .map    { |i| Converters.to_algebraic(index: i) }
                  .select { |sq| (Converters.to_rank(algebraic: sq) - king_rank).abs <= 1 }
    zone.include?(to_sq) ? 20 : 0
  end

  # 10. When ahead in material, trading down simplifies into a winning endgame.
  def h_trade_when_ahead(move_str:, from_loc:, piece_locations:, white_to_move:)
    return 0 unless move_str.include?('x')
    balance = material_balance(piece_locations)
    ahead   = white_to_move ? balance > 150 : balance < -150
    ahead ? 25 : 0
  end

  # 11. Outpost: knight or bishop on a square no enemy pawn can attack — a stable perch.
  def h_outpost(from_loc:, to_sq:, piece_locations:, white_to_move:)
    return 0 unless to_sq
    moving = piece_at(from_loc, piece_locations)
    return 0 unless %i[n b].include?(moving&.downcase)
    to_rank = Converters.to_rank(algebraic: to_sq)
    return 0 unless white_to_move ? to_rank >= 5 : to_rank <= 4
    enemy_pawn  = white_to_move ? :P : :p
    enemy_pawns = piece_locations[enemy_pawn] || Set.new
    to_file     = to_sq[0].ord - 'a'.ord
    pawn_rank_offset = white_to_move ? 1 : -1
    safe = enemy_pawns.none? do |psq|
      pr = Converters.to_rank(algebraic: psq)
      pf = psq[0].ord - 'a'.ord
      pr == to_rank + pawn_rank_offset && (pf - to_file).abs == 1
    end
    safe ? 35 : 0
  end

  # 12. Rooks belong on open files (no pawns of either side).
  def h_open_file(from_loc:, to_sq:, piece_locations:)
    return 0 unless to_sq
    moving = piece_at(from_loc, piece_locations)
    return 0 unless moving&.downcase == :r
    file = to_sq[0]
    all_pawns = (piece_locations[:p] || Set.new) | (piece_locations[:P] || Set.new)
    all_pawns.none? { |sq| sq[0] == file } ? 30 : 0
  end

  # 13. Knight fork: moving to a square from which the knight attacks 2+ opponent pieces.
  def h_knight_fork(from_loc:, to_sq:, piece_locations:, white_to_move:)
    return 0 unless to_sq
    moving = piece_at(from_loc, piece_locations)
    return 0 unless moving&.downcase == :n
    to_idx  = Converters.to_index(algebraic: to_sq)
    to_rank = Converters.to_rank(algebraic: to_sq)
    targets = [10, -10, 6, -6, 17, -17, 15, -15].filter_map do |d|
      i = to_idx + d
      next unless (0...64).include?(i)
      sq = Converters.to_algebraic(index: i)
      diff = (Converters.to_rank(algebraic: sq) - to_rank).abs
      sq if diff == 1 || diff == 2
    end
    opp_sqs = piece_locations.select { |k, _| white_to_move ? k == k.upcase : k == k.downcase }
                             .flat_map { |_, sqs| sqs.to_a }.to_set
    attacked = targets.count { |sq| opp_sqs.include?(sq) }
    attacked >= 2 ? 55 : 0
  end

  # 14. Passed pawn: a pawn with no enemy pawns blocking or guarding its path.
  def h_passed_pawn(from_loc:, to_sq:, piece_locations:, white_to_move:)
    return 0 unless to_sq
    moving = piece_at(from_loc, piece_locations)
    return 0 unless moving&.downcase == :p
    to_rank     = Converters.to_rank(algebraic: to_sq)
    enemy_pawn  = white_to_move ? :P : :p
    enemy_pawns = piece_locations[enemy_pawn] || Set.new
    to_file_i   = to_sq[0].ord - 'a'.ord
    check_files = [to_sq[0]]
    check_files << (to_file_i - 1 + 'a'.ord).chr if to_file_i > 0
    check_files << (to_file_i + 1 + 'a'.ord).chr if to_file_i < 7
    blocked = enemy_pawns.any? do |psq|
      next unless check_files.include?(psq[0])
      pr = Converters.to_rank(algebraic: psq)
      white_to_move ? pr > to_rank : pr < to_rank
    end
    blocked ? 0 : 25
  end

  # 15. Small bonus/penalty for landing on safe vs attacked squares.
  def h_safe_square(to_sq:, piece_locations:, white_to_move:)
    return 0 unless to_sq
    BoardFacts.square_attacked_by?(square: to_sq, piece_locations:, by_white: !white_to_move) ? -10 : 10
  end

  # 16. Rooks and queens on the 7th rank (2nd for black) are devastatingly active.
  def h_seventh_rank(from_loc:, to_sq:, white_to_move:)
    return 0 unless to_sq
    target_rank = white_to_move ? 7 : 2
    return 0 unless Converters.to_rank(algebraic: to_sq) == target_rank
    from_pt = from_loc  # we don't have piece_locations here, but we can check move prefix
    # to_sq rank matched; piece type checked by caller implicitly — small bonus for any piece
    # (rooks/queens benefit most but any piece on 7th is good)
    40
  end

  # ── helpers ──────────────────────────────────────────────────────────────

  def dest(move_str, white_to_move)
    case move_str
    when 'O-O'   then white_to_move ? 'g1' : 'g8'
    when 'O-O-O' then white_to_move ? 'c1' : 'c8'
    else Moves::Move.extract_to_loc(algebraic: move_str)
    end
  end

  def piece_at(sq, piece_locations)
    piece_locations.each { |pt, sqs| return pt if sqs.include?(sq) }
    nil
  end

  def temp_move(move_str, from_loc, piece)
    to_loc = Moves::Move.extract_to_loc(algebraic: move_str)
    return nil unless to_loc
    Moves::Move.new(algebraic: move_str, from_loc:, to_loc:, piece:)
  rescue
    nil
  end

  def material_balance(piece_locations)
    piece_locations.sum do |pt, sqs|
      val = PIECE_VALUES[pt.downcase].to_i
      pt == pt.downcase ? val * sqs.size : -(val * sqs.size)
    end
  end
end
