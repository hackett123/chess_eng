require_relative 'converters'
require 'set'

# Contains utility methods that are useful to several classes
module BoardFacts
  extend self # this lets the methods be defined without self. preceeding them

  EMPTY_SQUARE_CHAR = '0'

  # This is kinda dumb, but otherwise we have to do a select with a ternary on every legal_moves submodule method
  def piece_type_locations(piece_locations:, white:, piece_type:)
    pieces = piece_locations&.select do |colored_piece_type, locations|
      if white
        colored_piece_type == colored_piece_type.downcase && colored_piece_type.downcase == piece_type.downcase
      else
        colored_piece_type == colored_piece_type.upcase && colored_piece_type.downcase == piece_type.downcase
      end
    end
    if !pieces.nil? and pieces.any?
      return pieces.values.first
    end
    []
  end

  def piece_present(piece_locations:, square:)
    piece_locations.any? { |_, squares| squares.include?(square) }
  end

  def opponent_piece_at_square(white_to_move:, piece_locations:, square:)
    piece_locations.any? do |piece_type, squares|
      next false unless squares.include?(square)
      white_to_move ? piece_type == piece_type.upcase : piece_type == piece_type.downcase
    end
  end

  # Returns a signed integer - if square_one is a4 and square_two is c6, the difference is 2. but with opposite args, it's -2.
  def rank_distance(square_one:, square_two:)
    square_two[1] - square_one[1]
  end
    

  def different_rank(square_one:, square_two:)
    square_one[1] != square_two[1]
  end

  # Returns true if the given square is attacked by any piece belonging to by_white.
  # O(board dimension) — traces rays outward from the square rather than generating
  # all opponent moves. Used for check detection and castling safety checks.
  def square_attacked_by?(square:, piece_locations:, by_white:)
    board_str = Converters.board_string_from_piece_locations(piece_locations:)
    idx = Converters.to_index(algebraic: square)
    return false unless (0...64).include?(idx)
    rank = idx / 8   # 0-indexed (0 = rank 1)
    file = idx % 8   # 0-indexed (0 = file a)

    pawn_char   = by_white ? 'p' : 'P'
    knight_char = by_white ? 'n' : 'N'
    bishop_char = by_white ? 'b' : 'B'
    rook_char   = by_white ? 'r' : 'R'
    queen_char  = by_white ? 'q' : 'Q'
    king_char   = by_white ? 'k' : 'K'

    # Pawns attack diagonally forward; look backward from target square to find an attacker.
    # White pawns move +rank, so a white pawn on (rank-1, file±1) attacks here.
    pawn_rank_offset = by_white ? -1 : 1
    [-1, 1].each do |df|
      r = rank + pawn_rank_offset
      f = file + df
      next unless r.between?(0, 7) && f.between?(0, 7)
      return true if board_str[r * 8 + f] == pawn_char
    end

    # Knights
    [[-2,-1],[-2,1],[-1,-2],[-1,2],[1,-2],[1,2],[2,-1],[2,1]].each do |dr, df|
      r = rank + dr
      f = file + df
      next unless r.between?(0, 7) && f.between?(0, 7)
      return true if board_str[r * 8 + f] == knight_char
    end

    # Diagonals: bishop or queen
    [[1,1],[1,-1],[-1,1],[-1,-1]].each do |dr, df|
      r, f = rank + dr, file + df
      while r.between?(0, 7) && f.between?(0, 7)
        piece = board_str[r * 8 + f]
        if piece != EMPTY_SQUARE_CHAR
          return true if piece == bishop_char || piece == queen_char
          break
        end
        r += dr; f += df
      end
    end

    # Orthogonals: rook or queen
    [[1,0],[-1,0],[0,1],[0,-1]].each do |dr, df|
      r, f = rank + dr, file + df
      while r.between?(0, 7) && f.between?(0, 7)
        piece = board_str[r * 8 + f]
        if piece != EMPTY_SQUARE_CHAR
          return true if piece == rook_char || piece == queen_char
          break
        end
        r += dr; f += df
      end
    end

    # King (adjacent squares only)
    [[-1,-1],[-1,0],[-1,1],[0,-1],[0,1],[1,-1],[1,0],[1,1]].each do |dr, df|
      r = rank + dr
      f = file + df
      next unless r.between?(0, 7) && f.between?(0, 7)
      return true if board_str[r * 8 + f] == king_char
    end

    false
  end

end
