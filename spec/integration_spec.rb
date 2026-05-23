require_relative '../app/board'
require_relative '../app/fen_reader'

# Integration tests that play through complete games and verify board state.
# White pieces use lowercase symbols (:p, :r, :n, :b, :q, :k)
# Black pieces use uppercase symbols (:P, :R, :N, :B, :Q, :K)

describe 'Integration: Full Games' do

  def play(board, *moves)
    moves.flatten.each { |m| board.make_move(algebraic: m) }
  end

  # ────────────────────────────────────────────────────────────
  describe "Fool's Mate (shortest possible checkmate)" do
    let(:board) { Board.new }
    before { play(board, %w[f3 e5 g4 Qh4]) }

    it 'detects checkmate' do
      expect(board.game_status).to eq(:checkmate)
    end

    it 'is white to move (white is the one checkmated)' do
      expect(board.white_to_move).to eq(true)
    end

    it 'black queen is on h4' do
      expect(board.piece_locations[:Q]).to include('h4')
    end

    it 'white king is still on e1' do
      expect(board.piece_locations[:k]).to include('e1')
    end

    it 'last move is annotated with #' do
      expect(board.moves.last).to end_with('#')
    end

    it 'PGN ends with checkmate move' do
      expect(board.to_pgn).to eq('1. f3 e5 2. g4 Qh4#')
    end
  end

  # ────────────────────────────────────────────────────────────
  describe "Scholar's Mate" do
    let(:board) { Board.new }
    before { play(board, %w[e4 e5 Bc4 Nc6 Qh5 Nf6 Qxf7]) }

    it 'detects checkmate' do
      expect(board.game_status).to eq(:checkmate)
    end

    it 'is black to move (black is the one checkmated)' do
      expect(board.white_to_move).to eq(false)
    end

    it 'white queen is on f7' do
      expect(board.piece_locations[:q]).to include('f7')
    end

    it 'black king is still on e8' do
      expect(board.piece_locations[:K]).to include('e8')
    end

    it 'black has no legal moves' do
      legal = Moves::MoveGenerator.generate_black_legal_moves(piece_locations: board.piece_locations, en_passant_square: board.en_passant_square)
      expect(legal.values.flatten).to be_empty
    end

    it 'last move is annotated with #' do
      expect(board.moves.last).to end_with('#')
    end

    it 'Qh5 is not annotated with + (queen cannot reach e8 past f7 pawn)' do
      expect(board.moves[4]).to eq('Qh5')
    end
  end

  # ────────────────────────────────────────────────────────────
  describe 'Kingside castling' do
    let(:board) { Board.new }
    # Clear the kingside: move bishop and knight out, then castle
    before { play(board, %w[e4 e5 Nf3 Nc6 Bc4 Bc5 O-O]) }

    it 'white king lands on g1' do
      expect(board.piece_locations[:k]).to include('g1')
    end

    it 'white rook moves to f1' do
      expect(board.piece_locations[:r]).to include('f1')
    end

    it 'white rook is no longer on h1' do
      expect(board.piece_locations[:r]).not_to include('h1')
    end

    it 'white king is no longer on e1' do
      expect(board.piece_locations[:k]).not_to include('e1')
    end

    it 'kingside castling right is revoked' do
      expect(board.legal_castles).not_to include('k')
    end

    it 'queenside castling right is also revoked (king moved)' do
      expect(board.legal_castles).not_to include('q')
    end

    it 'game is ongoing' do
      expect(board.game_status).to eq(:ongoing)
    end
  end

  # ────────────────────────────────────────────────────────────
  describe 'Queenside castling' do
    let(:board) { Board.new }
    # Clear queenside: move queen, bishop, knight out, then castle
    before { play(board, %w[d4 d5 Nc3 Nc6 Bf4 Bf5 Qd2 Qd7 O-O-O]) }

    it 'white king lands on c1' do
      expect(board.piece_locations[:k]).to include('c1')
    end

    it 'white rook moves to d1' do
      expect(board.piece_locations[:r]).to include('d1')
    end

    it 'white rook is no longer on a1' do
      expect(board.piece_locations[:r]).not_to include('a1')
    end

    it 'white king is no longer on e1' do
      expect(board.piece_locations[:k]).not_to include('e1')
    end

    it 'queenside castling right is revoked' do
      expect(board.legal_castles).not_to include('q')
    end

    it 'game is ongoing' do
      expect(board.game_status).to eq(:ongoing)
    end
  end

  # ────────────────────────────────────────────────────────────
  describe 'En passant capture' do
    let(:board) { Board.new }
    # 1.e4 a6 2.e5 d5 — black double-pushes d5 next to white's e5 pawn
    # 3.exd6 — white captures en passant
    before { play(board, %w[e4 a6 e5 d5 exd6]) }

    it 'white pawn lands on d6' do
      expect(board.piece_locations[:p]).to include('d6')
    end

    it 'white pawn is no longer on e5' do
      expect(board.piece_locations[:p]).not_to include('e5')
    end

    it 'captured black d5 pawn is removed' do
      expect(board.piece_locations[:P]).not_to include('d5')
    end

    it 'd5 square is empty on the board string' do
      d5_idx = Converters.to_index(algebraic: 'd5')
      expect(board.board_string[d5_idx]).to eq('0')
    end

    it 'en passant square resets to nil' do
      expect(board.en_passant_square).to be_nil
    end
  end

  # ────────────────────────────────────────────────────────────
  describe 'En passant — black captures white' do
    let(:board) { Board.new }
    # 1.a4 e5 2.a5 b5 — white double-pushed a4, black double-pushes b5 next to white a5
    # 3.axb6 — white captures en passant
    before { play(board, %w[a4 e5 a5 b5 axb6]) }

    it 'white pawn lands on b6' do
      expect(board.piece_locations[:p]).to include('b6')
    end

    it 'captured black b5 pawn is removed' do
      expect(board.piece_locations[:P]).not_to include('b5')
    end
  end

  # ────────────────────────────────────────────────────────────
  describe 'Pawn promotion to queen' do
    # White pawn on a7, kings far from action
    let(:board) { FenReader.read_from_str('4k3/P7/8/8/8/8/8/4K3 w - - 0 1') }
    before { board.make_move(algebraic: 'a8=Q') }

    it 'white queen appears on a8' do
      expect(board.piece_locations[:q]).to include('a8')
    end

    it 'white pawn is no longer on a7' do
      expect(board.piece_locations[:p]).not_to include('a7')
    end

    it 'a8 square holds a white queen on the board string' do
      a8_idx = Converters.to_index(algebraic: 'a8')
      expect(board.board_string[a8_idx]).to eq('q')
    end
  end

  # ────────────────────────────────────────────────────────────
  describe 'Pawn promotion — capture and promote' do
    # White pawn on g7, black rook on h8
    let(:board) { FenReader.read_from_str('4k2r/6P1/8/8/8/8/8/4K3 w - - 0 1') }
    before { board.make_move(algebraic: 'gxh8=Q') }

    it 'white queen appears on h8' do
      expect(board.piece_locations[:q]).to include('h8')
    end

    it 'black rook on h8 is removed' do
      expect(board.piece_locations[:R]).not_to include('h8')
    end
  end

  # ────────────────────────────────────────────────────────────
  describe 'Stalemate detection' do
    # Black king on a8, white king on a6, white queen on b6 → black is stalemated
    let(:board) { FenReader.read_from_str('k7/8/KQ6/8/8/8/8/8 b - - 0 1') }

    it 'detects stalemate' do
      expect(board.game_status).to eq(:stalemate)
    end

    it 'is black to move' do
      expect(board.white_to_move).to eq(false)
    end
  end

  # ────────────────────────────────────────────────────────────
  describe 'Move disambiguation — two knights' do
    let(:board) { Board.new }

    it 'correctly picks the b1 knight with Nbc3' do
      board.make_move(algebraic: 'e4')
      board.make_move(algebraic: 'e5')
      board.make_move(algebraic: 'Nc3')  # b1 knight to c3
      board.make_move(algebraic: 'Nc6')
      # Now white has knights on c3 and g1; both can go to e2
      board.make_move(algebraic: 'Nge2')  # g1 knight
      expect(board.piece_locations[:n]).to include('e2')
      expect(board.piece_locations[:n]).to include('c3')
      expect(board.piece_locations[:n]).not_to include('g1')
    end
  end

  # ────────────────────────────────────────────────────────────
  describe 'Castling rights revoked on king move' do
    let(:board) { Board.new }
    before { play(board, %w[e4 e5 Nf3 Nc6 Bc4 Bc5 Ke2]) }

    it 'both white castling rights are gone after king moves' do
      expect(board.legal_castles).not_to include('k')
      expect(board.legal_castles).not_to include('q')
    end
  end

  # ────────────────────────────────────────────────────────────
  describe 'Castling rights revoked on rook move' do
    let(:board) { Board.new }
    before { play(board, %w[a4 a5 Ra3]) }

    it 'queenside castling right is revoked after a1 rook moves' do
      expect(board.legal_castles).not_to include('q')
    end

    it 'kingside castling right is still present' do
      expect(board.legal_castles).to include('k')
    end
  end

  # ────────────────────────────────────────────────────────────
  describe 'Invalid / nonsense input raises a clean error' do
    let(:board) { Board.new }

    it 'raises for completely invalid notation' do
      expect { board.make_move(algebraic: 'Zz9') }.to raise_error(RuntimeError)
    end

    it 'raises for an illegal move (blocked pawn)' do
      board.make_move(algebraic: 'e4')
      board.make_move(algebraic: 'e5')
      expect { board.make_move(algebraic: 'e5') }.to raise_error(RuntimeError)
    end
  end

  # ────────────────────────────────────────────────────────────
  describe "Opera Game — Paul Morphy vs Duke Karl & Count Isouard, Paris 1858" do
    # Famous miniature featuring sacrifices, castling, disambiguation, and back-rank mate.
    let(:board) { Board.new }
    let(:moves) do
      %w[
        e4    e5
        Nf3   d6
        d4    Bg4
        dxe5  Bxf3
        Qxf3  dxe5
        Bc4   Nf6
        Qb3   Qe7
        Nc3   c6
        Bg5   b5
        Nxb5  cxb5
        Bxb5  Nbd7
        O-O-O Rd8
        Rxd7  Rxd7
        Rd1   Qe6
        Bxd7  Nxd7
        Qb8   Nxb8
        Rd8
      ]
    end

    before { play(board, moves) }

    it 'ends in checkmate' do
      expect(board.game_status).to eq(:checkmate)
    end

    it 'is black to move (black is checkmated)' do
      expect(board.white_to_move).to eq(false)
    end

    it 'white rook is on d8 (the mating piece)' do
      expect(board.piece_locations[:r]).to include('d8')
    end

    it 'black king is still on e8' do
      expect(board.piece_locations[:K]).to include('e8')
    end

    it 'black has no legal moves' do
      legal = Moves::MoveGenerator.generate_black_legal_moves(piece_locations: board.piece_locations, en_passant_square: board.en_passant_square)
      expect(legal.values.flatten).to be_empty
    end

    it 'last move is annotated with #' do
      expect(board.moves.last).to end_with('#')
    end
  end

  # ────────────────────────────────────────────────────────────
  describe 'Halfmove clock (50-move rule)' do
    let(:board) { Board.new }

    it 'starts at 0' do
      expect(board.halfmove_clock).to eq(0)
    end

    it 'increments on non-pawn, non-capture moves' do
      board.make_move(algebraic: 'Nf3')
      expect(board.halfmove_clock).to eq(1)
      board.make_move(algebraic: 'Nf6')
      expect(board.halfmove_clock).to eq(2)
    end

    it 'resets on pawn move' do
      board.make_move(algebraic: 'Nf3')
      board.make_move(algebraic: 'e5')
      expect(board.halfmove_clock).to eq(0)
    end

    it 'resets on capture' do
      play(board, %w[e4 d5 exd5])
      expect(board.halfmove_clock).to eq(0)
    end

    it 'reports draw_50_move when clock reaches 100' do
      # Set up a position where knights shuffle without pawn moves or captures
      b = FenReader.read_from_str('4k3/8/8/8/8/8/8/4K2N w - - 99 1')
      b.make_move(algebraic: 'Ng3')
      expect(b.game_status).to eq(:draw_50_move)
    end
  end

  # ────────────────────────────────────────────────────────────
  describe 'Threefold repetition' do
    let(:board) { Board.new }

    it 'detects draw after the same position appears 3 times' do
      # Knights cycle back to starting position 3 times
      4.times do
        board.make_move(algebraic: 'Nf3')
        board.make_move(algebraic: 'Nf6')
        board.make_move(algebraic: 'Ng1')
        board.make_move(algebraic: 'Ng8')
      end
      expect(board.game_status).to eq(:draw_repetition)
    end

    it 'is ongoing before the third repetition' do
      # Initial position is already in history (count=1).
      # After 1 cycle (4 moves) the starting position appears twice — still ongoing.
      1.times do
        board.make_move(algebraic: 'Nf3')
        board.make_move(algebraic: 'Nf6')
        board.make_move(algebraic: 'Ng1')
        board.make_move(algebraic: 'Ng8')
      end
      expect(board.game_status).to eq(:ongoing)
    end
  end

  # ────────────────────────────────────────────────────────────
  describe 'Insufficient material' do
    it 'K vs K is a draw' do
      b = FenReader.read_from_str('4k3/8/8/8/8/8/8/4K3 w - - 0 1')
      expect(b.game_status).to eq(:draw_insufficient)
    end

    it 'K+N vs K is a draw' do
      b = FenReader.read_from_str('4k3/8/8/8/8/8/8/4K2N w - - 0 1')
      expect(b.game_status).to eq(:draw_insufficient)
    end

    it 'K+B vs K is a draw' do
      b = FenReader.read_from_str('4k3/8/8/8/8/8/8/3BK3 w - - 0 1')
      expect(b.game_status).to eq(:draw_insufficient)
    end

    it 'K vs K+N is a draw' do
      b = FenReader.read_from_str('4k2n/8/8/8/8/8/8/4K3 w - - 0 1')
      expect(b.game_status).to eq(:draw_insufficient)
    end

    it 'K+Q vs K is NOT a draw' do
      b = FenReader.read_from_str('4k3/8/8/8/8/8/8/3QK3 w - - 0 1')
      expect(b.game_status).to eq(:ongoing)
    end

    it 'K+R vs K is NOT a draw' do
      b = FenReader.read_from_str('4k3/8/8/8/8/8/8/3RK3 w - - 0 1')
      expect(b.game_status).to eq(:ongoing)
    end
  end

  # ────────────────────────────────────────────────────────────
  describe 'PGN export' do
    it "generates correct PGN for Scholar's Mate" do
      b = Board.new
      play(b, %w[e4 e5 Bc4 Nc6 Qh5 Nf6 Qxf7])
      expect(b.to_pgn).to eq("1. e4 e5 2. Bc4 Nc6 3. Qh5 Nf6 4. Qxf7#")
    end

    it 'generates correct PGN for Fool\'s Mate' do
      b = Board.new
      play(b, %w[f3 e5 g4 Qh4])
      expect(b.to_pgn).to eq('1. f3 e5 2. g4 Qh4#')
    end
  end

  # ────────────────────────────────────────────────────────────
  describe 'Pawn edge-of-board wrap — no illegal diagonal capture' do
    it 'h-file pawn cannot capture onto a-file of next rank' do
      b = FenReader.read_from_str('4k3/8/8/7P/8/8/8/4K3 w - - 0 1')
      white_moves = Moves::MoveGenerator.generate_white_legal_moves(piece_locations: b.piece_locations)
      # h5 pawn should only have h6 as a legal move, not a wrapping diagonal
      expect(white_moves['h5']).to eq(['h6'])
    end

    it 'a-file pawn cannot capture onto h-file of previous rank' do
      b = FenReader.read_from_str('4k3/P7/8/8/8/8/8/4K3 w - - 0 1')
      white_moves = Moves::MoveGenerator.generate_white_legal_moves(piece_locations: b.piece_locations)
      # a7 pawn can only push to a8 (generates promotion moves), not wrap to h-file
      expect(white_moves['a7'].all? { |m| m.start_with?('a8') }).to be true
    end
  end

  # ────────────────────────────────────────────────────────────
  describe 'Scandinavian Defence — opening line' do
    let(:board) { Board.new }
    let(:moves) do
      %w[e4 d5 exd5 Qxd5 Nf3 Bg4 Be2 Nf6 d4 c6 h3 Bh5 c4 Qa5]
    end

    before { play(board, moves) }

    it 'plays through without error and game is ongoing' do
      expect(board.game_status).to eq(:ongoing)
    end

    it 'white has a pawn on d4' do
      expect(board.piece_locations[:p]).to include('d4')
    end

    it 'black queen is on a5' do
      expect(board.piece_locations[:Q]).to include('a5')
    end
  end

  # ────────────────────────────────────────────────────────────
  describe 'Caro-Kann Advanced — opening line' do
    let(:board) { Board.new }
    let(:moves) do
      %w[e4 c6 d4 d5 e5 c5 dxc5 Nc6 f4 e6 Be3 Nh6 c3 Nf5 Bf2]
    end

    before { play(board, moves) }

    it 'plays through without error and game is ongoing' do
      expect(board.game_status).to eq(:ongoing)
    end

    it 'white pawn structure is on e5 and f4' do
      expect(board.piece_locations[:p]).to include('e5')
      expect(board.piece_locations[:p]).to include('f4')
    end

    it 'black knight is on f5' do
      expect(board.piece_locations[:N]).to include('f5')
    end
  end

end
