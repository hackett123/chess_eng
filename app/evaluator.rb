require_relative 'board_facts'
require_relative 'board_manipulation'
require_relative 'move_generator'
require_relative 'converters'
require_relative 'heuristics'

# Static position evaluator + minimax search.
# Scores are in centipawns from white's perspective (positive = white better).
module Evaluator
  extend self

  PIECE_VALUES = { p: 100, n: 320, b: 330, r: 500, q: 900, k: 0 }.freeze
  MATE_SCORE   = 100_000
  CASTLING_TO  = { 'O-O' => { true => 'g1', false => 'g8' },
                   'O-O-O' => { true => 'c1', false => 'c8' } }.freeze

  def evaluate(piece_locations:)
    score = 0
    piece_locations.each do |piece_type, squares|
      value = PIECE_VALUES[piece_type.downcase]
      next if value.nil? || squares.empty?
      score += piece_type == piece_type.downcase ? value * squares.size : -(value * squares.size)
    end
    score
  end

  # Returns the best move string (algebraic) for the side to move, searching 3 plies deep.
  def best_move(piece_locations:, white_to_move:, en_passant_square: nil, legal_castles: '')
    all_legal = white_to_move ?
      Moves::MoveGenerator.generate_white_legal_moves(piece_locations:, en_passant_square:, legal_castles:) :
      Moves::MoveGenerator.generate_black_legal_moves(piece_locations:, en_passant_square:, legal_castles:)

    candidates = all_legal.flat_map { |from, tos| tos.map { |m| [from, m] } }
    return nil if candidates.empty?

    heat       = Heuristics.heatmap(piece_locations:)
    candidates = Heuristics.rank_candidates(candidates:, piece_locations:, white_to_move:, heat:)
    depth      = search_depth(piece_locations)
    best_score    = white_to_move ? -Float::INFINITY : Float::INFINITY
    best_move_str = nil
    alpha         = -Float::INFINITY
    beta          =  Float::INFINITY

    candidates.each do |from_loc, move_str|
      move_obj = build_move_fast(from_loc, move_str, piece_locations, white_to_move)
      next unless move_obj

      new_locs = BoardManipulation.update_piece_locations(
        piece_locations: piece_locations.transform_values(&:dup),
        move: move_obj, en_passant_square:
      )

      score = minimax(
        piece_locations: new_locs,
        white_to_move:   !white_to_move,
        en_passant_square: next_ep(move_obj),
        legal_castles:   next_castling_rights(legal_castles, move_obj),
        depth:,
        alpha:, beta:
      )

      if white_to_move
        if score > best_score
          best_score    = score
          best_move_str = move_str
        end
        alpha = [alpha, score].max
      else
        if score < best_score
          best_score    = score
          best_move_str = move_str
        end
        beta = [beta, score].min
      end
    end

    best_move_str
  end

  private

  # Maps piece count to minimax depth (best_move adds 1 ply at root, so total = depth + 1).
  # Fewer pieces → lower branching factor → deeper search stays fast.
  def search_depth(piece_locations)
    total = piece_locations.values.sum(&:size)
    if    total <= 12 then 4   # 5 total plies — endgame
    elsif total <= 20 then 3   # 4 total plies — late middlegame
    else                   2   # 3 total plies — opening / middlegame
    end
  end

  def minimax(piece_locations:, white_to_move:, en_passant_square:, legal_castles:, depth:, alpha:, beta:)
    return evaluate(piece_locations:) if depth == 0

    all_legal = white_to_move ?
      Moves::MoveGenerator.generate_white_legal_moves(piece_locations:, en_passant_square:, legal_castles:) :
      Moves::MoveGenerator.generate_black_legal_moves(piece_locations:, en_passant_square:, legal_castles:)

    candidates = all_legal.flat_map { |from, tos| tos.map { |m| [from, m] } }

    if candidates.empty?
      king_sq = BoardFacts.piece_type_locations(piece_locations:, white: white_to_move, piece_type: :k).first
      in_check = king_sq && BoardFacts.square_attacked_by?(square: king_sq, piece_locations:, by_white: !white_to_move)
      return in_check ? (white_to_move ? -MATE_SCORE : MATE_SCORE) : 0
    end

    if white_to_move
      best = -Float::INFINITY
      candidates.each do |from_loc, move_str|
        move_obj = build_move_fast(from_loc, move_str, piece_locations, true)
        next unless move_obj

        new_locs = BoardManipulation.update_piece_locations(
          piece_locations: piece_locations.transform_values(&:dup),
          move: move_obj, en_passant_square:
        )
        score = minimax(
          piece_locations: new_locs, white_to_move: false,
          en_passant_square: next_ep(move_obj),
          legal_castles: next_castling_rights(legal_castles, move_obj),
          depth: depth - 1, alpha:, beta:
        )
        best  = [best, score].max
        alpha = [alpha, best].max
        break if beta <= alpha
      end
      best
    else
      best = Float::INFINITY
      candidates.each do |from_loc, move_str|
        move_obj = build_move_fast(from_loc, move_str, piece_locations, false)
        next unless move_obj

        new_locs = BoardManipulation.update_piece_locations(
          piece_locations: piece_locations.transform_values(&:dup),
          move: move_obj, en_passant_square:
        )
        score = minimax(
          piece_locations: new_locs, white_to_move: true,
          en_passant_square: next_ep(move_obj),
          legal_castles: next_castling_rights(legal_castles, move_obj),
          depth: depth - 1, alpha:, beta:
        )
        best = [best, score].min
        beta = [beta, best].min
        break if beta <= alpha
      end
      best
    end
  end

  def build_move_fast(from_loc, move_str, piece_locations, white_to_move)
    piece_type = piece_locations.each { |pt, sqs| break pt if sqs.include?(from_loc) }
    return nil unless piece_type.is_a?(Symbol)
    to_loc = CASTLING_TO.dig(move_str, white_to_move) ||
             Moves::Move.extract_to_loc(algebraic: move_str)
    Moves::Move.new(algebraic: move_str, from_loc:, to_loc:, piece: piece_type)
  end

  def next_ep(move)
    return nil unless move.piece.downcase == :p
    from_rank = Converters.to_rank(algebraic: move.from_loc)
    to_rank   = Converters.to_rank(algebraic: move.to_loc)
    return nil unless (to_rank - from_rank).abs == 2
    "#{move.from_loc[0]}#{(from_rank + to_rank) / 2}"
  end

  def next_castling_rights(rights, move)
    rights = rights.dup
    case move.from_loc
    when 'e1' then rights.delete!('k'); rights.delete!('q')
    when 'e8' then rights.delete!('K'); rights.delete!('Q')
    when 'h1' then rights.delete!('k')
    when 'a1' then rights.delete!('q')
    when 'h8' then rights.delete!('K')
    when 'a8' then rights.delete!('Q')
    end
    rights
  end
end
