require_relative 'move'
require_relative 'converters'
require_relative 'move_generator'
require_relative 'board_facts'
require_relative 'board_manipulation'
require 'set'

class Board
# Public API:
# make_move(algebraic:) - takes in algebraic notation; raises on illegal move
# game_status           - returns :ongoing, :checkmate, :stalemate,
#                         :draw_50_move, :draw_repetition, or :draw_insufficient
# to_pgn                - returns move list in PGN format
# show                  - returns (and optionally prints) a visual of the board

  attr_reader :piece_locations, :board_string, :moves, :white_to_move,
              :legal_castles, :en_passant_square, :halfmove_clock

  PIECE_DISPLAY = {
    K: 'K', Q: 'Q', B: 'B', N: 'N', P: 'P', R: 'R',
    k: 'k', q: 'q', b: 'b', n: 'n', p: 'p', r: 'r'
  }

  LIGHT_SQ      = "\e[48;5;180m"
  DARK_SQ       = "\e[48;5;94m"
  WHITE_PC      = "\e[97;1m"
  BLACK_PC      = "\e[30;1m"
  ANSI_RESET    = "\e[0m"


  def initialize(piece_locations: nil, board_string: nil, white_to_move: nil, legal_castles: nil, en_passant_square: nil, halfmove_clock: nil)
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
    @halfmove_clock = halfmove_clock || 0
    @position_history = [position_key]
  end

  # Returns :ongoing, :checkmate, :stalemate, :draw_50_move,
  #         :draw_repetition, or :draw_insufficient
  def game_status
    return :draw_50_move      if @halfmove_clock >= 100
    return :draw_repetition   if @position_history.count(position_key) >= 3
    return :draw_insufficient if insufficient_material?

    all_moves = white_to_move ?
      Moves::MoveGenerator.generate_white_legal_moves(piece_locations:, en_passant_square:, legal_castles:) :
      Moves::MoveGenerator.generate_black_legal_moves(piece_locations:, en_passant_square:, legal_castles:)
    return :ongoing if all_moves&.any? { |_, legal| legal.any? }

    king_sq = BoardFacts.piece_type_locations(piece_locations:, white: white_to_move, piece_type: :k).first
    in_check = BoardFacts.square_attacked_by?(square: king_sq, piece_locations:, by_white: !white_to_move)
    in_check ? :checkmate : :stalemate
  end

  def make_move(algebraic:, print: false)
    user_suffix = algebraic[/[+#]$/] || ''
    move = Moves::Move.from_algebraic(algebraic:, piece_locations:, white_to_move:, legal_castles:, en_passant_square:)

    unless user_suffix.empty?
      actual = preview_check_annotation(move:)
      raise "Move does not give #{user_suffix == '#' ? 'checkmate' : 'check'}" unless user_suffix == actual
    end

    print_move(algebraic:) if print
    _make_move(move:)
    show(print:)
  end

  # Returns the full move list in PGN move-text format, e.g. "1. e4 e5 2. Nf3 Nc6"
  def to_pgn
    moves.each_slice(2).each_with_index.map do |pair, i|
      "#{i + 1}. #{pair.join(' ')}"
    end.join(' ')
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
      piece_str = (PIECE_DISPLAY[c.to_sym] || '.') + ' '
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

  def render
    rows = []
    board_string.chars.each_slice(8).each_with_index do |rank_chars, i|
      row = " #{i + 1} "
      rank_chars.each_with_index do |c, j|
        sq_color = (i + j).odd? ? LIGHT_SQ : DARK_SQ
        if c == '0'
          row += "#{sq_color}   #{ANSI_RESET}"
        else
          pc_color = c == c.upcase ? BLACK_PC : WHITE_PC
          row += "#{sq_color}#{pc_color} #{PIECE_DISPLAY[c.to_sym]} #{ANSI_RESET}"
        end
      end
      rows << row
    end
    rows.reverse!
    rows << "   #{ ('a'..'h').map { |f| " #{f} " }.join }"
    rows.join("\n")
  end

private

  # At this point we assume the move is legal.
  def _make_move(move:)
    @board_string = BoardManipulation.update_board_string(board_string:, move:, en_passant_square:)
    @piece_locations = BoardManipulation.update_piece_locations(piece_locations:, move:, en_passant_square:)
    @legal_castles = update_castling_rights(move:)
    @en_passant_square = compute_en_passant_square(move:)
    @halfmove_clock = reset_halfmove_clock?(move:) ? 0 : @halfmove_clock + 1
    @white_to_move = !white_to_move
    @moves << move.algebraic + check_annotation
    @position_history << position_key
  end

  def check_annotation
    compute_check_annotation(piece_locations:, white_to_move:, en_passant_square:)
  end

  def preview_check_annotation(move:)
    locs_copy = piece_locations.transform_values(&:dup)
    new_locs  = BoardManipulation.update_piece_locations(piece_locations: locs_copy, move:, en_passant_square:)
    new_ep    = compute_en_passant_square(move:)
    compute_check_annotation(piece_locations: new_locs, white_to_move: !white_to_move, en_passant_square: new_ep)
  end

  def compute_check_annotation(piece_locations:, white_to_move:, en_passant_square:)
    king_sq = BoardFacts.piece_type_locations(piece_locations:, white: white_to_move, piece_type: :k).first
    return '' unless king_sq
    return '' unless BoardFacts.square_attacked_by?(square: king_sq, piece_locations:, by_white: !white_to_move)

    all_moves = white_to_move ?
      Moves::MoveGenerator.generate_white_legal_moves(piece_locations:, en_passant_square:, legal_castles:) :
      Moves::MoveGenerator.generate_black_legal_moves(piece_locations:, en_passant_square:, legal_castles:)
    all_moves&.any? { |_, legal| legal.any? } ? '+' : '#'
  end

  def reset_halfmove_clock?(move:)
    move.piece.downcase == :p || move.algebraic.include?('x')
  end

  def compute_en_passant_square(move:)
    return nil unless move.piece.downcase == :p
    from_rank = Converters.to_rank(algebraic: move.from_loc)
    to_rank = Converters.to_rank(algebraic: move.to_loc)
    return nil unless (to_rank - from_rank).abs == 2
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

  # A unique key for the current position, used for threefold-repetition detection.
  def position_key
    [board_string, white_to_move, legal_castles, en_passant_square]
  end

  # True when neither side has enough material to deliver checkmate.
  INSUFFICIENT_SETS = [
    [Set[:k],    Set[:K]   ],  # K vs K
    [Set[:k,:n], Set[:K]   ],  # K+N vs K
    [Set[:k,:b], Set[:K]   ],  # K+B vs K
    [Set[:k],    Set[:K,:N]],  # K vs K+N
    [Set[:k],    Set[:K,:B]],  # K vs K+B
  ].freeze

  def insufficient_material?
    white_types = piece_locations.select { |k, v| k.downcase == k && !v.empty? }.keys.to_set
    black_types = piece_locations.select { |k, v| k.upcase == k && !v.empty? }.keys.to_set
    INSUFFICIENT_SETS.any? { |w, b| white_types == w && black_types == b }
  end
end
