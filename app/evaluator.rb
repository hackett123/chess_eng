require_relative 'board_facts'
require_relative 'move_generator'

# Static position evaluator.
# Returns a score in centipawns from white's perspective (positive = white better).
module Evaluator
  extend self

  PIECE_VALUES = { p: 100, n: 320, b: 330, r: 500, q: 900, k: 0 }.freeze

  def evaluate(piece_locations:)
    score = 0
    piece_locations.each do |piece_type, squares|
      value = PIECE_VALUES[piece_type.downcase]
      next if value.nil? || squares.empty?
      count = squares.size
      # white pieces are lowercase — positive; black (uppercase) — negative
      score += piece_type == piece_type.downcase ? value * count : -(value * count)
    end
    score
  end

  # Pick the best move for the given side using 1-ply minimax (looks one full move ahead).
  # Returns the chosen move string (algebraic), or nil if no moves.
  def best_move(piece_locations:, white_to_move:, en_passant_square: nil, legal_castles: '')
    all_legal = white_to_move ?
      Moves::MoveGenerator.generate_white_legal_moves(piece_locations:, en_passant_square:) :
      Moves::MoveGenerator.generate_black_legal_moves(piece_locations:, en_passant_square:)

    candidates = all_legal.flat_map { |from, tos| tos.map { |to| [from, to] } }
    return nil if candidates.empty?

    scored = candidates.filter_map do |from, move_str|
      move_obj = begin
        Moves::Move.from_algebraic(
          algebraic: move_str, piece_locations:,
          white_to_move:, legal_castles:, en_passant_square:
        )
      rescue
        next
      end

      future = piece_locations.transform_values(&:dup)
      future = BoardManipulation.update_piece_locations(
        piece_locations: future, move: move_obj, en_passant_square:
      )
      [evaluate(piece_locations: future) + rand(-5..5), from, move_str]
    end

    return nil if scored.empty?
    _, _from, move_str = white_to_move ? scored.max_by(&:first) : scored.min_by(&:first)
    move_str
  end
end
