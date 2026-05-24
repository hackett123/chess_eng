require_relative 'move_generator'

# Basic wrapper for tuple of move details. Example:
# Bxc6, b5, c6
# Note that to_loc and piece are redundant but included for simplicity
module Moves
  class Move
    attr_reader :algebraic, :from_loc, :to_loc, :piece
    def initialize(algebraic:, from_loc:, to_loc:, piece:)
      @algebraic = algebraic
      @from_loc = from_loc
      @to_loc = to_loc
      @piece = piece
    end

    CASTLING_DETAILS = {
      'O-O'   => { white: { from: 'e1', to: 'g1', right: 'k' }, black: { from: 'e8', to: 'g8', right: 'K' } },
      'O-O-O' => { white: { from: 'e1', to: 'c1', right: 'q' }, black: { from: 'e8', to: 'c8', right: 'Q' } }
    }

    # Given just algebraic notation, create a full move object
    # Requires the hash of all piece locations, and can save time by receiving the white_to_move bool
    # Raises an error if the move is illegal
    def self.from_algebraic(algebraic:, piece_locations:, white_to_move:, legal_castles: '', en_passant_square: nil)
      algebraic = algebraic.delete('+#')
      if CASTLING_DETAILS.key?(algebraic)
        return from_castling(algebraic:, piece_locations:, white_to_move:, legal_castles:)
      end

      piece_type = self.extract_piece_type(algebraic:, white_to_move:)
      disambig = extract_disambiguation(algebraic:)
      # Strip disambiguation character to get the bare move that the generator produces
      bare_algebraic = disambig ? algebraic.sub(disambig, '') : algebraic

      all_moves = MoveGenerator.legal_moves_for(piece_type:, piece_locations:, en_passant_square:)
      move = all_moves
        .select { |from_square, moves|
          moves.include?(bare_algebraic) && matches_disambiguation(from_square:, disambig:)
        }
        .first
      unless move.nil?
        return Move.new(algebraic:, from_loc: move[0], to_loc: self.extract_to_loc(algebraic:), piece: piece_type)
      end
      raise 'Could not find a legal move based on this algebraic input'
    end

    def self.from_castling(algebraic:, piece_locations:, white_to_move:, legal_castles:)
      side = white_to_move ? :white : :black
      details = CASTLING_DETAILS[algebraic][side]
      right = details[:right]
      raise 'Castling not available' unless legal_castles.include?(right)

      piece_type = white_to_move ? :k : :K
      MoveGenerator.assert_castling_legal!(algebraic:, piece_locations:, white_to_move:)
      Move.new(algebraic:, from_loc: details[:from], to_loc: details[:to], piece: piece_type)
    end

    def ==(other)
      self.class == other.class &&
      @algebraic == other.algebraic &&
      self.from_loc == other.from_loc &&
      self.to_loc == other.to_loc &&
      self.piece == other.piece
    end

    def self.extract_piece_type(algebraic:, white_to_move:)
      piece_type = is_pawn_move(algebraic:) ? 'p' : algebraic[0]
      white_to_move ? piece_type.downcase.to_sym : piece_type.upcase.to_sym
    end

    def self.extract_to_loc(algebraic:)
      algebraic.split("=")[0].chars[-2..].join
    end

    # Returns the disambiguation character from notation like Nce2, R1e4, or nil if none
    def self.extract_disambiguation(algebraic:)
      return nil if is_pawn_move(algebraic:)
      # Non-pawn: [PieceType][disambig?][to_loc] where to_loc is always last 2 chars (before =)
      base = algebraic.split('=')[0]
      # piece letter + optional capture x + optional disambig + 2-char square
      # strip piece letter and any 'x'
      rest = base[1..].delete('x')
      # rest is now either "e2" (no disambig) or "ce2" or "1e2" (with disambig)
      rest.length > 2 ? rest[0] : nil
    end

    def self.matches_disambiguation(from_square:, disambig:)
      return true if disambig.nil?
      if disambig =~ /[a-h]/
        from_square[0] == disambig  # file disambiguation
      else
        from_square[1] == disambig  # rank disambiguation
      end
    end

    private
    def self.is_pawn_move(algebraic:)
      algebraic[0].downcase == algebraic[0]
    end
  end
end
