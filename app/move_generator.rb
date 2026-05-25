require_relative 'converters'
require_relative 'board_facts'
require_relative 'board_manipulation'
require 'json'

module Moves
  module MoveGenerator extend self


    # This defines the common mixin, Piece, that implements the public `legal_moves` method for each piece type, and
    # returns a hash of format { starting_square: [legal_destination_squares] }
    # Modules which include `Piece` must define the private methods `piece_type` and `legal_moves_single_piece` sub-modules return lists of algebraic notation. It contains
    module Piece extend self
      def legal_moves(piece_locations:, white_to_move:, filter_out_moves_that_put_us_in_check: true, en_passant_square: nil)
        our_king_location = ::BoardFacts.piece_type_locations(piece_locations:, white: white_to_move, piece_type: :k).first
        this_piece_locations = ::BoardFacts.piece_type_locations(piece_locations:, white: white_to_move, piece_type:)
        this_piece_locations&.map do |loc|
          possible_moves = legal_moves_single_piece(loc:, piece_locations:, white_to_move:, en_passant_square:)
          if filter_out_moves_that_put_us_in_check
            possible_moves = possible_moves.reject { |move| does_move_put_us_in_check(piece_locations:, white_to_move:, move:, from_loc: loc, king_position: our_king_location, en_passant_square:) }
          end
          [loc, possible_moves]
        end.to_h
      end

      def in_bounds(index)
        (0...64).include?(index)
      end

      private
      def piece_type
        raise "Not Implemented!"
      end

      # O(board_dimension) per candidate move: applies the move to a cloned position,
      # then uses square_attacked_by? to check if the king square is under attack.
      # Previously O(moves²) because it regenerated all opponent moves per candidate.
      def does_move_put_us_in_check(piece_locations:, white_to_move:, move:, from_loc:, king_position:, en_passant_square: nil)
        raise "CANNOT FIND KING" if king_position.nil? || king_position.empty?

        moving_piece = Move.extract_piece_type(algebraic: move, white_to_move:)
        to_loc = Move.extract_to_loc(algebraic: move)
        full_move_obj = Move.new(algebraic: move, from_loc:, to_loc:, piece: moving_piece)

        future_piece_locations = piece_locations.transform_values(&:dup)
        future_piece_locations = BoardManipulation.update_piece_locations(
          piece_locations: future_piece_locations, move: full_move_obj, en_passant_square:
        )

        king_loc = moving_piece.downcase == :k ? to_loc : king_position
        ::BoardFacts.square_attacked_by?(square: king_loc, piece_locations: future_piece_locations, by_white: !white_to_move)
      end

    end

    module Pawn extend self
      include Piece

      private
      def piece_type
        :p
      end

      PROMOTION_PIECES = %w[Q R B N]

      def legal_moves_single_piece(loc:, piece_locations:, white_to_move:, en_passant_square: nil)
        sign = white_to_move ? 1 : -1
        promotion_rank = white_to_move ? 8 : 1
        moves = []
        index = ::Converters.to_index(algebraic: loc)
        push_index = index + (sign * 8)
        push_square = ::Converters.to_algebraic(index: push_index)

        # Push 1 square...
        unless ::BoardFacts.piece_present(piece_locations:, square: push_square)
          if ::Converters.to_rank(algebraic: push_square) == promotion_rank
            PROMOTION_PIECES.each { |p| moves << "#{push_square}=#{p}" }
          else
            moves << push_square
          end
        end

        # Push 2 squares...
        if on_starting_rank(loc:, white_to_move:)
          double_push_index = index + (sign * 8 * 2)
          double_push_square = ::Converters.to_algebraic(index: double_push_index)
          reqs = [
            !::BoardFacts.piece_present(piece_locations:, square: double_push_square),
            !::BoardFacts.piece_present(piece_locations:, square: push_square)
          ]
          moves << double_push_square if reqs.all?
        end

        # Capture (normal + en passant)...
        # push_index ± 1 can wrap to an adjacent rank at board edges (e.g. h-file + 1 = a-file next rank).
        # Guard by requiring the candidate is on the same rank as push_square.
        push_rank = ::Converters.to_rank(algebraic: push_square)
        capture_prefix = "#{loc[0]}x"
        capture_candidates = [push_index - 1, push_index + 1]
        capture_candidates.each do |candidate|
          next unless (0...64).include?(candidate)
          algebraic_candidate = ::Converters.to_algebraic(index: candidate)
          next unless ::Converters.to_rank(algebraic: algebraic_candidate) == push_rank

          is_en_passant = algebraic_candidate == en_passant_square
          normal_capture = ::BoardFacts.piece_present(piece_locations:, square: algebraic_candidate) &&
                           ::BoardFacts.opponent_piece_at_square(white_to_move:, piece_locations:, square: algebraic_candidate)

          if normal_capture
            if ::Converters.to_rank(algebraic: algebraic_candidate) == promotion_rank
              PROMOTION_PIECES.each { |p| moves << "#{capture_prefix}#{algebraic_candidate}=#{p}" }
            else
              moves << "#{capture_prefix}#{algebraic_candidate}"
            end
          elsif is_en_passant
            moves << "#{capture_prefix}#{algebraic_candidate}"
          end
        end
        moves
      end

      def on_starting_rank(loc:, white_to_move:)
        if white_to_move
          ::Converters::to_rank(algebraic: loc) == 2
        else
          ::Converters::to_rank(algebraic: loc) == 7
        end
      end
    end

    module Rook extend self
      include Piece

      private
      def piece_type
        :r
      end

      def legal_moves_single_piece(loc:, piece_locations:, white_to_move:, en_passant_square: nil)
        up_moves = vertical_moves(sign: 1, loc:, piece_locations:, white_to_move:)
        down_moves = vertical_moves(sign: -1, loc:, piece_locations:, white_to_move:)
        left_moves = horizontal_moves(sign: -1, loc:, piece_locations:, white_to_move:)
        right_moves = horizontal_moves(sign: 1, loc:, piece_locations:, white_to_move:)
        up_moves + down_moves + left_moves + right_moves
      end

      def directional_moves(dir:, loc:, piece_locations:, white_to_move:)
        # TODO - extract out horizontal_moves / vertical_moves common behavior here
      end

      def horizontal_moves(sign:, loc:, piece_locations:, white_to_move:)
        moves = []
        starting_rank = ::Converters.to_rank(algebraic: loc)
        curr_index = ::Converters.to_index(algebraic: loc) + (sign * 1)
        collision = ::BoardFacts.piece_present(piece_locations:, square: ::Converters.to_algebraic(index: curr_index))
        while !collision and in_bounds(curr_index) and starting_rank == ::Converters.to_rank(algebraic: ::Converters.to_algebraic(index: curr_index))
          moves << "R#{::Converters.to_algebraic(index: curr_index)}"
          curr_index += (sign * 1)
          collision = ::BoardFacts.piece_present(piece_locations:, square: ::Converters.to_algebraic(index: curr_index))
        end
        if collision && in_bounds(curr_index) && starting_rank == ::Converters.to_rank(algebraic: ::Converters.to_algebraic(index: curr_index))
          if ::BoardFacts.opponent_piece_at_square(white_to_move:, piece_locations:, square: ::Converters.to_algebraic(index: curr_index))
            moves << "Rx#{::Converters.to_algebraic(index: curr_index)}"
          end
        end
        moves
      end

      def vertical_moves(sign:, loc:, piece_locations:, white_to_move:)
        moves = []
        curr_index = ::Converters.to_index(algebraic: loc) + (sign * 8)
        collision = ::BoardFacts.piece_present(piece_locations:, square: ::Converters.to_algebraic(index: curr_index))
        while !collision and in_bounds(curr_index)
          moves << "R#{::Converters.to_algebraic(index: curr_index)}"
          curr_index += (sign * 8)
          collision = ::BoardFacts.piece_present(piece_locations:, square: ::Converters.to_algebraic(index: curr_index))
        end
        if collision
          if ::BoardFacts.opponent_piece_at_square(white_to_move:, piece_locations:, square: ::Converters.to_algebraic(index: curr_index))
            moves << "Rx#{::Converters.to_algebraic(index: curr_index)}"
          end
        end
        moves
      end
    end

    module Knight extend self
      include Piece

      private
      def piece_type
        :n
      end

      # L shape is formed by (+-8, +-2), and (+-16, +-1). These correspond to the horizontal and vertical Ls
      # for each of those 8 squares, check 1) on board, 2) appropriate rank distance from knight, and 3) piece present
      def legal_moves_single_piece(loc:, piece_locations:, white_to_move:, en_passant_square: nil)
        index = ::Converters.to_index(algebraic: loc)
        horizontal_l_candidates = [index + 8 + 2, index + 8 - 2, index - 8 + 2, index - 8 - 2]
        vertical_l_candidates = [index + 16 + 1, index + 16 - 1, index - 16 + 1, index - 16 - 1]

        starting_rank = ::Converters.to_rank(algebraic: loc)

        # Must be one rank different from starting square
        horizontal_l_candidates.select! do |c|
          candidate_rank = ::Converters.to_rank(algebraic: ::Converters.to_algebraic(index: c))
          (candidate_rank - starting_rank).abs == 1
        end
        # Must be two rank different from starting square
        vertical_l_candidates.select! do |c|
          # candidate_rank = ::Converters.to_rank(algebraic: ::Converters.to_algebraic(index: c))
          candidate_rank = ::Converters.to_rank(algebraic: ::Converters.to_algebraic(index: c))
          (candidate_rank - starting_rank).abs == 2
        end

        (horizontal_l_candidates + vertical_l_candidates)
          .select { |c| in_bounds(c) }
          .map { |c| ::Converters.to_algebraic(index: c) }
          .map { |square|
            if ::BoardFacts.piece_present(piece_locations:, square:)
              if ::BoardFacts.opponent_piece_at_square(white_to_move:, piece_locations:, square:)
                "Nx#{square}"
              end
            else
              "N#{square}"
            end
          }.compact
      end
    end
    module Bishop extend self
      include Piece

      private
      def piece_type
        :b
      end

      def legal_moves_single_piece(loc:, piece_locations:, white_to_move:, en_passant_square: nil)
        up_right_moves = diagonal_moves(offset: 9, loc:, piece_locations:, white_to_move:)
        down_right_moves = diagonal_moves(offset: -7, loc:, piece_locations:, white_to_move:)
        up_left_moves = diagonal_moves(offset: 7, loc:, piece_locations:, white_to_move:)
        down_left_moves = diagonal_moves(offset: -9, loc:, piece_locations:, white_to_move:)

        up_right_moves + down_right_moves + up_left_moves + down_left_moves
      end

      def diagonal_moves(offset:, loc:, piece_locations:, white_to_move:)
        moves = []
        curr_index = ::Converters.to_index(algebraic: loc) + offset
        collision = ::BoardFacts.piece_present(piece_locations:, square: ::Converters.to_algebraic(index: curr_index))
        last_rank = ::Converters.to_rank(algebraic: loc)
        curr_rank = ::Converters.to_rank(algebraic: ::Converters.to_algebraic(index: curr_index))
        while !collision and in_bounds(curr_index) and ((curr_rank - last_rank).abs == 1)
          moves << "B#{::Converters.to_algebraic(index: curr_index)}"
          curr_index += offset
          last_rank = curr_rank
          curr_rank = ::Converters.to_rank(algebraic: ::Converters.to_algebraic(index: curr_index))
          collision = ::BoardFacts.piece_present(piece_locations:, square: ::Converters.to_algebraic(index: curr_index))
        end

        if collision && in_bounds(curr_index) && ((curr_rank - last_rank).abs == 1)
          if ::BoardFacts.opponent_piece_at_square(white_to_move:, piece_locations:, square: ::Converters.to_algebraic(index: curr_index))
            moves << "Bx#{::Converters.to_algebraic(index: curr_index)}"
          end
        end
        moves
      end
    end

    module Queen extend self
      include Piece

      private
      def piece_type
        :q
      end

      def legal_moves_single_piece(loc:, piece_locations:, white_to_move:, en_passant_square: nil)
        bishop_ish_moves = Bishop.send(:legal_moves_single_piece, loc:, piece_locations:, white_to_move:)
        rook_ish_moves = Rook.send(:legal_moves_single_piece, loc:, piece_locations:, white_to_move:)
        queen_moves = bishop_ish_moves + rook_ish_moves
        queen_moves.map { |m| "Q#{m[1..]}" }
      end
    end
    module King extend self
      include Piece

      private
      def piece_type
        :k
      end

      def legal_moves_single_piece(loc:, piece_locations:, white_to_move:, en_passant_square: nil)
        # we could just get the queen moves and filter by radii of 1, but I don't think that's more elegant
        index = ::Converters.to_index(algebraic: loc)
        rank = ::Converters.to_rank(algebraic: loc)

        up_moves = [index + 7, index + 8, index + 9]
          .select { |i| in_bounds(i) }
          .map { |i| ::Converters.to_algebraic(index: i) }
        lateral_moves = [index - 1, index + 1]
          .select { |i| in_bounds(i) }
          .map { |i| ::Converters.to_algebraic(index: i) }
        down_moves = [index - 9, index - 8, index - 7]
          .select { |i| in_bounds(i) }
          .map { |i| ::Converters.to_algebraic(index: i) }

        up_moves.filter! { |m| ::Converters.to_rank(algebraic: m) - rank == 1 }
        lateral_moves.filter! { |m| ::Converters.to_rank(algebraic: m) - rank == 0 }
        down_moves.filter! { |m| ::Converters.to_rank(algebraic: m) - rank == -1 }

        (up_moves + lateral_moves + down_moves).map do |m|
          if ::BoardFacts.piece_present(piece_locations:, square: m)
            if ::BoardFacts.opponent_piece_at_square(white_to_move:, piece_locations:, square: m)
              "Kx#{m}"
            end
          else
            "K#{m}"
            end
        end.compact
      end
    end

    CASTLING_PATHS = {
      'O-O'   => { white: { between: ['f1', 'g1'], king_path: ['e1', 'f1', 'g1'] },
                   black: { between: ['f8', 'g8'], king_path: ['e8', 'f8', 'g8'] } },
      'O-O-O' => { white: { between: ['b1', 'c1', 'd1'], king_path: ['e1', 'd1', 'c1'] },
                   black: { between: ['b8', 'c8', 'd8'], king_path: ['e8', 'd8', 'c8'] } }
    }

    def assert_castling_legal!(algebraic:, piece_locations:, white_to_move:)
      side = white_to_move ? :white : :black
      paths = CASTLING_PATHS[algebraic][side]

      paths[:between].each do |sq|
        raise 'Castling path is blocked' if ::BoardFacts.piece_present(piece_locations:, square: sq)
      end

      paths[:king_path].each do |sq|
        if ::BoardFacts.square_attacked_by?(square: sq, piece_locations:, by_white: !white_to_move)
          raise 'King passes through or into check while castling'
        end
      end
    end

    PIECE_TYPE_TO_MODULE = {
      p: Pawn,
      r: Rook,
      n: Knight,
      b: Bishop,
      q: Queen,
      k: King
    }

    def legal_moves_for(piece_type:, piece_locations:, filter_out_moves_that_put_us_in_check: true, en_passant_square: nil)
      white_to_move = piece_type.downcase == piece_type
      piece_module = PIECE_TYPE_TO_MODULE[piece_type.downcase]
      return {} unless piece_module
      piece_module.legal_moves(piece_locations:, white_to_move:, filter_out_moves_that_put_us_in_check:, en_passant_square:)
    end

    def generate_white_legal_moves(piece_locations:, filter_out_moves_that_put_us_in_check: true, en_passant_square: nil, legal_castles: '')
      pieces = piece_locations.keys.select { |k| k.downcase == k }
      moves  = generate_moves_for_side(pieces:, piece_locations:, filter_out_moves_that_put_us_in_check:, en_passant_square:) || {}
      add_castling_moves(moves:, piece_locations:, white_to_move: true, legal_castles:)
      moves
    end

    def generate_black_legal_moves(piece_locations:, filter_out_moves_that_put_us_in_check: true, en_passant_square: nil, legal_castles: '')
      pieces = piece_locations.keys.select { |k| k.upcase == k }
      moves  = generate_moves_for_side(pieces:, piece_locations:, filter_out_moves_that_put_us_in_check:, en_passant_square:) || {}
      add_castling_moves(moves:, piece_locations:, white_to_move: false, legal_castles:)
      moves
    end

    private

    def generate_moves_for_side(pieces:, piece_locations:, filter_out_moves_that_put_us_in_check: true, en_passant_square: nil)
      move_hashes = pieces.map { |piece_type| legal_moves_for(piece_type:, piece_locations:, filter_out_moves_that_put_us_in_check:, en_passant_square:) }
      move_hashes.reduce(&:merge)
    end

    # Appends "O-O" / "O-O-O" to the king's move list when castling is legal.
    # assert_castling_legal! already verifies the path is clear and unattacked.
    def add_castling_moves(moves:, piece_locations:, white_to_move:, legal_castles:)
      rights = white_to_move ? [['O-O', 'k'], ['O-O-O', 'q']] : [['O-O', 'K'], ['O-O-O', 'Q']]
      king_sq = ::BoardFacts.piece_type_locations(piece_locations:, white: white_to_move, piece_type: :k).first
      return unless king_sq
      rights.each do |castle, right|
        next unless legal_castles.include?(right)
        begin
          assert_castling_legal!(algebraic: castle, piece_locations:, white_to_move:)
          (moves[king_sq] ||= []) << castle
        rescue
          # path blocked or through check — skip
        end
      end
    end

  end
end
