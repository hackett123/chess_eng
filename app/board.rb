require_relative 'move'
require_relative 'converters'
require_relative 'move_generator'
require_relative 'board_facts'
require_relative 'board_manipulation'
require 'set'

class Board
# Public API:
# make_move(move) - takes in algebraic notation
# show - outputs a string visual of the board

  attr_reader :piece_locations, :board_string, :moves, :white_to_move, :legal_castles, :en_passant_square

  PIECE_TYPE_TO_SYMBOLS = {
   K: '♔️',
   Q: '♕️',
   B: '♗️',
   N: '♘️',
   P: '♙️',
   R: '♖️',
   k: '♚️',
   q: '♛️',
   b: '♝️',
   n: '♞️',
   p: '♟',
   r: '♜'
  }

  def initialize(piece_locations: nil, board_string: nil, white_to_move: nil, legal_castles: nil, en_passant_square: nil)
    @piece_locations = piece_locations || {
      p: ['a2', 'b2', 'c2', 'd2', 'e2', 'f2', 'g2', 'h2'].to_set,
      r: ['a1', 'h1'].to_set,
      n: ['b1', 'g1'].to_set,
      b: ['c1', 'f1'].to_set,
      q: ['d1'].to_set,
      k: ['e1'].to_set,
      P: ['a7', 'b7', 'c7', 'd7', 'e7', 'f7', 'g7', 'h7'].to_set,
      R: ['a8', 'h8'].to_set,
      N: ['b8', 'g8'].to_set,
      B: ['c8', 'f8'].to_set,
      Q: ['d8'].to_set,
      K: ['e8'].to_set
    }
    @board_string = board_string || "rnbqkbnrpppppppp00000000000000000000000000000000PPPPPPPPRNBQKBNR"
    @moves = []
    @white_to_move = white_to_move.nil? ? true : white_to_move
    @legal_castles = legal_castles || 'kqKQ'
    @en_passant_square = en_passant_square
  end

  def game_status
    all_moves = white_to_move ?
      Moves::MoveGenerator.generate_white_legal_moves(piece_locations:) :
      Moves::MoveGenerator.generate_black_legal_moves(piece_locations:)
    return :ongoing if all_moves&.any? { |_, moves| moves.any? }

    king_sq = BoardFacts.piece_type_locations(piece_locations:, white: white_to_move, piece_type: :k).first
    opponent_attacks = white_to_move ?
      Moves::MoveGenerator.generate_black_legal_moves(piece_locations:, filter_out_moves_that_put_us_in_check: false) :
      Moves::MoveGenerator.generate_white_legal_moves(piece_locations:, filter_out_moves_that_put_us_in_check: false)
    in_check = opponent_attacks&.any? { |_, moves| moves.any? { |m| m.include?("x#{king_sq}") } }
    in_check ? :checkmate : :stalemate
  end

  def make_move(algebraic:, print: false)
    print_move(algebraic:) if print
    _make_move(move: Moves::Move.from_algebraic(algebraic:, piece_locations:, white_to_move:, legal_castles:, en_passant_square:))
    show(print:)
  end

  def print_move(algebraic:)
    move_str = ''
    move_str += "#{1 + (moves.length / 2)}."
    move_str += '..' unless white_to_move
    move_str += algebraic
    p move_str
  end

  def show(print: false)
    # Will use a basic cli output for now.
    ranks, rank = [], ""
    board_string.each_char.with_index do |c, i|
      next_rank = ((i % 8 == 0) and (i > 0)) 
      if next_rank
        ranks.append(rank.strip)
        rank = ""
      end
      piece_str = (PIECE_TYPE_TO_SYMBOLS[c.to_sym] || "-") + ' '
      rank += piece_str
    end
    # get last rank in
    ranks << rank.strip

    # flip for visual correctness
    ranks = ranks.reverse

    if print
      for rank in ranks
        p rank
      end
      p ''
    end

    ranks.join("\n")
  end

private
  # At this point we assume the move is legal.
  def _make_move(move:)
    @moves << move.algebraic
    @board_string = BoardManipulation.update_board_string(board_string:, move:, en_passant_square:)
    @piece_locations = BoardManipulation.update_piece_locations(piece_locations:, move:, en_passant_square:)
    @legal_castles = update_castling_rights(move:)
    @en_passant_square = compute_en_passant_square(move:)
    @white_to_move = !white_to_move
  end

  def compute_en_passant_square(move:)
    return nil unless move.piece.downcase == :p
    from_rank = Converters.to_rank(algebraic: move.from_loc)
    to_rank = Converters.to_rank(algebraic: move.to_loc)
    return nil unless (to_rank - from_rank).abs == 2
    # en passant target is the square behind the double-pushed pawn
    ep_rank = (from_rank + to_rank) / 2
    "#{move.from_loc[0]}#{ep_rank}"
  end

  def update_castling_rights(move:)
    rights = legal_castles.dup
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
