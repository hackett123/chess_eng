require_relative 'board_facts'
require_relative 'converters'

module BoardManipulation extend self

  ROOK_CASTLING_MOVES = {
    'O-O'   => { white: { from: 'h1', to: 'f1' }, black: { from: 'h8', to: 'f8' } },
    'O-O-O' => { white: { from: 'a1', to: 'd1' }, black: { from: 'a8', to: 'd8' } }
  }

  def update_board_string(board_string:, move:, en_passant_square: nil)
      index_from = Converters.to_index(algebraic: move.from_loc)
      index_to = Converters.to_index(algebraic: move.to_loc)
      piece_char = promotion_piece(move) || move.piece.to_s
      board_string = board_string[0...index_from] + "0" + board_string[(index_from + 1)..-1]
      board_string = board_string[0...index_to] + piece_char + board_string[(index_to + 1)..-1]

      if ROOK_CASTLING_MOVES.key?(move.algebraic)
        white = move.piece.to_s == move.piece.to_s.downcase
        rook = ROOK_CASTLING_MOVES[move.algebraic][white ? :white : :black]
        rook_char = white ? 'r' : 'R'
        ri_from = Converters.to_index(algebraic: rook[:from])
        ri_to = Converters.to_index(algebraic: rook[:to])
        board_string = board_string[0...ri_from] + "0" + board_string[(ri_from + 1)..-1]
        board_string = board_string[0...ri_to] + rook_char + board_string[(ri_to + 1)..-1]
      end

      # En passant: remove the captured pawn (which is on the same rank as the capturing pawn, not at to_loc)
      ep_captured = en_passant_captured_square(move, en_passant_square)
      if ep_captured
        ep_idx = Converters.to_index(algebraic: ep_captured)
        board_string = board_string[0...ep_idx] + "0" + board_string[(ep_idx + 1)..-1]
      end

      board_string
    end

    def update_piece_locations(piece_locations:, move:, en_passant_square: nil)
      # Remove the piece that was previously on that square, if there was one
      if BoardFacts.piece_present(piece_locations:, square: move.to_loc)
        piece_locations.select { |p, squares| squares.include?(move.to_loc) }.first[1].delete(move.to_loc)
      end

      # Remove piece from its starting square
      locs = piece_locations[move.piece.to_sym]
      locs.reject! { |l| l == move.from_loc }

      # Place promoted piece, or the moving piece
      promoted = promotion_piece(move)
      if promoted
        promoted_sym = promoted.to_sym
        piece_locations[promoted_sym] ||= Set.new
        piece_locations[promoted_sym] << move.to_loc
      else
        locs << move.to_loc
      end

      # Move rook for castling
      if ROOK_CASTLING_MOVES.key?(move.algebraic)
        white = move.piece.to_s == move.piece.to_s.downcase
        rook = ROOK_CASTLING_MOVES[move.algebraic][white ? :white : :black]
        rook_sym = white ? :r : :R
        piece_locations[rook_sym].reject! { |l| l == rook[:from] }
        piece_locations[rook_sym] << rook[:to]
      end

      # Remove en-passant captured pawn
      ep_captured = en_passant_captured_square(move, en_passant_square)
      if ep_captured
        piece_locations.select { |_, squares| squares.include?(ep_captured) }.first&.last&.delete(ep_captured)
      end

      piece_locations
    end

    private
    def promotion_piece(move)
      return nil unless move.algebraic.include?('=')
      promo_char = move.algebraic.split('=').last[0]
      move.piece.to_s == move.piece.to_s.downcase ? promo_char.downcase : promo_char.upcase
    end

    def en_passant_captured_square(move, en_passant_square)
      return nil unless en_passant_square
      return nil unless move.piece.downcase == :p
      return nil unless move.to_loc == en_passant_square
      # The captured pawn is on the same file as to_loc but same rank as from_loc
      "#{move.to_loc[0]}#{move.from_loc[1]}"
    end

  end
