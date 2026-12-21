#!/usr/bin/env ruby
# Round-robin tournament.  Every player is a lambda (Board → move_string).
# Heuristic players: greedy pick by a single heuristic score, random tiebreak, no lookahead.
# Minimax players:   Evaluator.best_move at a fixed depth (1–4 plies total).

$LOAD_PATH.unshift __dir__
require_relative 'board'
require_relative 'move_generator'
require_relative 'heuristics'
require_relative 'evaluator'
require_relative 'board_manipulation'
require_relative 'board_facts'
require_relative 'converters'
require_relative 'move'

MAX_HALFMOVES = 150

# ── helpers for heuristic players ─────────────────────────────────────────────

def legal_candidates(board)
  gen = board.white_to_move ?
    Moves::MoveGenerator.generate_white_legal_moves(
      piece_locations:   board.piece_locations,
      en_passant_square: board.en_passant_square,
      legal_castles:     board.legal_castles) :
    Moves::MoveGenerator.generate_black_legal_moves(
      piece_locations:   board.piece_locations,
      en_passant_square: board.en_passant_square,
      legal_castles:     board.legal_castles)
  gen.flat_map { |from, tos| tos.map { |m| [from, m] } }
end

def dest_sq(move_str, white_to_move)
  case move_str
  when 'O-O'   then white_to_move ? 'g1' : 'g8'
  when 'O-O-O' then white_to_move ? 'c1' : 'c8'
  else Moves::Move.extract_to_loc(algebraic: move_str)
  end
end

def score_candidate(heuristic, from_loc, move_str, to_sq, pl, wtm, heat)
  case heuristic
  when :h_heatmap
    Heuristics.send(:h_heatmap, to_sq:, heat:)
  when :h_material_gain
    Heuristics.send(:h_material_gain, move_str:, from_loc:, to_sq:, piece_locations: pl)
  when :h_avoids_hanging
    Heuristics.send(:h_avoids_hanging, from_loc:, to_sq:, move_str:, piece_locations: pl, white_to_move: wtm)
  when :h_gives_check
    Heuristics.send(:h_gives_check, from_loc:, move_str:, piece_locations: pl, white_to_move: wtm)
  when :h_center_control
    Heuristics.send(:h_center_control, to_sq:)
  when :h_development
    Heuristics.send(:h_development, from_loc:, to_sq:, piece_locations: pl, white_to_move: wtm)
  when :h_promotion_push
    Heuristics.send(:h_promotion_push, from_loc:, to_sq:, piece_locations: pl, white_to_move: wtm)
  when :h_castle
    Heuristics.send(:h_castle, move_str:)
  when :h_king_attack
    Heuristics.send(:h_king_attack, to_sq:, piece_locations: pl, white_to_move: wtm)
  when :h_trade_when_ahead
    Heuristics.send(:h_trade_when_ahead, move_str:, from_loc:, piece_locations: pl, white_to_move: wtm)
  when :h_outpost
    Heuristics.send(:h_outpost, from_loc:, to_sq:, piece_locations: pl, white_to_move: wtm)
  when :h_open_file
    Heuristics.send(:h_open_file, from_loc:, to_sq:, piece_locations: pl)
  when :h_knight_fork
    Heuristics.send(:h_knight_fork, from_loc:, to_sq:, piece_locations: pl, white_to_move: wtm)
  when :h_passed_pawn
    Heuristics.send(:h_passed_pawn, from_loc:, to_sq:, piece_locations: pl, white_to_move: wtm)
  when :h_safe_square
    Heuristics.send(:h_safe_square, to_sq:, piece_locations: pl, white_to_move: wtm)
  when :h_seventh_rank
    Heuristics.send(:h_seventh_rank, from_loc:, to_sq:, white_to_move: wtm)
  else
    0
  end
end

def pick_heuristic(heuristic, board)
  candidates = legal_candidates(board)
  return nil if candidates.empty?

  pl   = board.piece_locations
  wtm  = board.white_to_move
  heat = heuristic == :h_heatmap ? Heuristics.heatmap(piece_locations: pl) : nil

  best_score = -Float::INFINITY
  best_moves = []

  candidates.each do |from, move_str|
    to_sq = dest_sq(move_str, wtm)
    s = score_candidate(heuristic, from, move_str, to_sq, pl, wtm, heat)
    if s > best_score
      best_score = s
      best_moves = [move_str]
    elsif s == best_score
      best_moves << move_str
    end
  end

  best_moves.sample
end

def pick_minimax(depth, board)
  Evaluator.best_move(
    piece_locations:   board.piece_locations,
    white_to_move:     board.white_to_move,
    en_passant_square: board.en_passant_square,
    legal_castles:     board.legal_castles,
    fixed_depth:       depth
  )
end

# ── player roster ─────────────────────────────────────────────────────────────

PLAYERS = [
  { name: 'Heatmap',          move: ->(b) { pick_heuristic(:h_heatmap, b) } },
  { name: 'Material Gain',    move: ->(b) { pick_heuristic(:h_material_gain, b) } },
  { name: 'Avoids Hanging',   move: ->(b) { pick_heuristic(:h_avoids_hanging, b) } },
  { name: 'Gives Check',      move: ->(b) { pick_heuristic(:h_gives_check, b) } },
  { name: 'Center Control',   move: ->(b) { pick_heuristic(:h_center_control, b) } },
  { name: 'Development',      move: ->(b) { pick_heuristic(:h_development, b) } },
  { name: 'Promotion Push',   move: ->(b) { pick_heuristic(:h_promotion_push, b) } },
  { name: 'Castle',           move: ->(b) { pick_heuristic(:h_castle, b) } },
  { name: 'King Attack',      move: ->(b) { pick_heuristic(:h_king_attack, b) } },
  { name: 'Trade When Ahead', move: ->(b) { pick_heuristic(:h_trade_when_ahead, b) } },
  { name: 'Outpost',          move: ->(b) { pick_heuristic(:h_outpost, b) } },
  { name: 'Open File',        move: ->(b) { pick_heuristic(:h_open_file, b) } },
  { name: 'Knight Fork',      move: ->(b) { pick_heuristic(:h_knight_fork, b) } },
  { name: 'Passed Pawn',      move: ->(b) { pick_heuristic(:h_passed_pawn, b) } },
  { name: 'Safe Square',      move: ->(b) { pick_heuristic(:h_safe_square, b) } },
  { name: 'Seventh Rank',     move: ->(b) { pick_heuristic(:h_seventh_rank, b) } },
  # Minimax players — fixed_depth N means N+1 plies total (root counts as 1)
  { name: '1-ply Minimax',    move: ->(b) { pick_minimax(0, b) } },
  { name: '2-ply Minimax',    move: ->(b) { pick_minimax(1, b) } },
  { name: '3-ply Minimax',    move: ->(b) { pick_minimax(2, b) } },
  { name: '4-ply Minimax',    move: ->(b) { pick_minimax(3, b) } },
].freeze

# ── game engine ───────────────────────────────────────────────────────────────

# Returns :white_wins, :black_wins, or :draw.
def play_game(white_player, black_player)
  board = Board.new

  MAX_HALFMOVES.times do
    status = board.game_status
    unless status == :ongoing
      return :draw unless status == :checkmate
      return board.white_to_move ? :black_wins : :white_wins
    end

    player = board.white_to_move ? white_player : black_player
    move   = player[:move].call(board)
    return :draw unless move
    board.make_move(algebraic: move)
  end

  :draw
end

# ── run tournament ────────────────────────────────────────────────────────────

records = PLAYERS.to_h { |p| [p[:name], { pts: 0.0, w: 0, d: 0, l: 0 }] }

pairs   = PLAYERS.combination(2).to_a
total   = pairs.size * 2
game_no = 0
start_t = Time.now

pairs.each do |wp, bp|
  [[wp, bp], [bp, wp]].each do |white, black|
    game_no += 1
    elapsed = (Time.now - start_t).round
    eta     = game_no > 1 ? ((elapsed.to_f / (game_no - 1)) * (total - game_no + 1)).round : '?'
    print "\r[#{game_no}/#{total}] #{white[:name]} (W) vs #{black[:name]} (B)  " \
          "#{elapsed}s elapsed, ~#{eta}s remaining   "
    $stdout.flush

    result = play_game(white, black)

    case result
    when :white_wins
      records[white[:name]][:w]   += 1
      records[white[:name]][:pts] += 1.0
      records[black[:name]][:l]   += 1
    when :black_wins
      records[black[:name]][:w]   += 1
      records[black[:name]][:pts] += 1.0
      records[white[:name]][:l]   += 1
    else
      records[white[:name]][:d]   += 1
      records[white[:name]][:pts] += 0.5
      records[black[:name]][:d]   += 1
      records[black[:name]][:pts] += 0.5
    end
  end
end

# ── print standings ───────────────────────────────────────────────────────────

elapsed_total = (Time.now - start_t).round
puts "\n\nRound-Robin Tournament  (#{PLAYERS.size} players, #{total} games, #{elapsed_total}s)"
puts '=' * 67
puts "%-2s  %-22s  %5s  %4s  %4s  %4s  %6s" % ['#', 'Player', 'Pts', 'W', 'D', 'L', 'Win%']
puts '-' * 67

records.sort_by { |_, r| [-r[:pts], -r[:w]] }.each_with_index do |(name, r), i|
  played  = r[:w] + r[:d] + r[:l]
  win_pct = played > 0 ? (r[:pts] / played * 100).round(1) : 0.0
  puts "%-2d  %-22s  %5.1f  %4d  %4d  %4d  %5.1f%%" % [i + 1, name, r[:pts], r[:w], r[:d], r[:l], win_pct]
end

puts '=' * 67
