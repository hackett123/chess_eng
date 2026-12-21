require 'sinatra'
require 'sinatra/json'
require 'json'
require_relative 'board'
require_relative 'evaluator'
require_relative 'opening_book'
require_relative 'fen_reader'
require_relative 'move_generator'
require_relative 'move'

set :port,          4567
set :bind,          '0.0.0.0'
set :public_folder, File.join(__dir__, '..', 'public')

BOOK = OpeningBook.new

def init_game(human_white: true, opening_name: nil, fen: nil)
  {
    board:        fen ? FenReader.read_from_str(fen) : Board.new,
    in_book:      fen.nil?,
    human_white:  human_white,
    opening_name: opening_name,
    last_move:    nil,
    notice:       nil
  }
end

$state = init_game

# ── board helpers ─────────────────────────────────────────────────────────────

def pieces_map(board)
  {}.tap do |h|
    board.piece_locations.each { |pt, sqs| sqs.each { |sq| h[sq] = pt.to_s } }
  end
end

# Resolve destination square for any move string (handles castling).
def dest_for(move_str, white_to_move)
  case move_str
  when 'O-O'   then white_to_move ? 'g1' : 'g8'
  when 'O-O-O' then white_to_move ? 'c1' : 'c8'
  else Moves::Move.extract_to_loc(algebraic: move_str)
  end
end

def legal_moves_for_board(board)
  board.white_to_move ?
    Moves::MoveGenerator.generate_white_legal_moves(
      piece_locations: board.piece_locations, en_passant_square: board.en_passant_square,
      legal_castles: board.legal_castles) :
    Moves::MoveGenerator.generate_black_legal_moves(
      piece_locations: board.piece_locations, en_passant_square: board.en_passant_square,
      legal_castles: board.legal_castles)
end

# { from_sq => [to_sq, ...] } — used by the frontend for click highlighting.
def destinations_map(board)
  {}.tap do |h|
    legal_moves_for_board(board).each do |from_sq, moves|
      dests = moves.map { |m| dest_for(m, board.white_to_move) }.compact.uniq
      h[from_sq] = dests unless dests.empty?
    end
  end
end

# Find the move string matching a (from, to) click pair.
# Auto-promotes to queen when multiple promotion options exist.
def resolve_move(from, to, board)
  moves = (legal_moves_for_board(board)[from] || [])
            .select { |m| dest_for(m, board.white_to_move) == to }
  moves.find { |m| m.include?('=Q') } || moves.first
end

# Find the from-square for a move string (needed to track last move for engine moves).
def from_sq_for(move_str, board)
  clean = move_str.delete('+#')
  legal_moves_for_board(board).find { |_, tos| tos.include?(clean) }&.first
end

# ── state serialisation ───────────────────────────────────────────────────────

def state_json(state)
  board   = state[:board]
  opening = state[:in_book] ? BOOK.current_name(board.moves) : nil
  {
    pieces:       pieces_map(board),
    white_to_move: board.white_to_move,
    human_white:  state[:human_white],
    status:       board.game_status,
    moves:        board.moves,
    destinations: destinations_map(board),
    in_book:      state[:in_book],
    opening:      opening,
    notice:       state[:notice],
    last_move:    state[:last_move]
  }
end

# ── routes ────────────────────────────────────────────────────────────────────

get '/' do
  send_file File.join(settings.public_folder, 'index.html')
end

get '/api/state' do
  json state_json($state)
end

# Human makes a move: POST { move: "e4" }
post '/api/move' do
  data     = JSON.parse(request.body.read)
  move_str = data['move'].to_s.strip
  board    = $state[:board]

  begin
    move = Moves::Move.from_algebraic(
      algebraic:         move_str,
      piece_locations:   board.piece_locations,
      white_to_move:     board.white_to_move,
      legal_castles:     board.legal_castles,
      en_passant_square: board.en_passant_square
    )
    board.make_move(algebraic: move_str)
    $state[:last_move] = { from: move.from_loc, to: move.to_loc }
    $state[:notice]    = nil

    if $state[:in_book] && !BOOK.in_book?(board.moves, opening_filter: $state[:opening_name])
      $state[:in_book] = false
      $state[:notice]  = "Out of book after #{board.moves.last}"
    end

    json state_json($state)
  rescue RuntimeError => e
    halt 422, json(error: e.message)
  end
end

# Engine makes a move (called by the frontend after the human's move resolves).
post '/api/engine_move' do
  board = $state[:board]
  move  = nil

  if $state[:in_book]
    candidates = BOOK.next_moves(board.moves, opening_filter: $state[:opening_name])
    if candidates.any?
      move = candidates.sample
    else
      $state[:in_book] = false
    end
  end

  move ||= Evaluator.best_move(
    piece_locations:   board.piece_locations,
    white_to_move:     board.white_to_move,
    en_passant_square: board.en_passant_square,
    legal_castles:     board.legal_castles
  )

  halt 422, json(error: 'Engine has no legal moves') unless move

  from = from_sq_for(move, board)
  to   = from ? dest_for(move, board.white_to_move) : nil

  board.make_move(algebraic: move)
  $state[:last_move] = from ? { from: from, to: to } : nil
  $state[:notice]    = nil

  if $state[:in_book] && !BOOK.in_book?(board.moves, opening_filter: $state[:opening_name])
    $state[:in_book] = false
  end

  json state_json($state)
end

# Start a new game: POST { human_color: "white"|"black", opening: "Ruy Lopez", fen: "" }
post '/api/new_game' do
  data         = JSON.parse(request.body.read)
  human_white  = data['human_color'] != 'black'
  opening_name = data['opening'].to_s.strip.then { |s| s.empty? ? nil : s }
  fen          = data['fen'].to_s.strip.then      { |s| s.empty? ? nil : s }

  $state = init_game(human_white:, opening_name:, fen:)
  $state[:notice] = opening_name ? "Requested line: #{opening_name}" : nil

  json state_json($state)
end
