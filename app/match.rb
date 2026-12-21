#!/usr/bin/env ruby
# Plays 3-ply minimax vs 4-ply minimax and renders each move live.
# Usage: ruby app/match.rb [games]  (default: 1 game)

$LOAD_PATH.unshift __dir__
require_relative 'board'
require_relative 'move_generator'
require_relative 'heuristics'
require_relative 'evaluator'
require_relative 'board_manipulation'
require_relative 'board_facts'
require_relative 'converters'
require_relative 'move'

MAX_HALFMOVES = 200
NUM_GAMES     = (ARGV[0] || 1).to_i

def pick(depth, board)
  Evaluator.best_move(
    piece_locations:   board.piece_locations,
    white_to_move:     board.white_to_move,
    en_passant_square: board.en_passant_square,
    legal_castles:     board.legal_castles,
    fixed_depth:       depth
  )
end

def material(piece_locations)
  vals = { p: 100, n: 320, b: 330, r: 500, q: 900, k: 0 }
  piece_locations.sum { |pt, sqs| (pt == pt.downcase ? 1 : -1) * vals[pt.downcase].to_i * sqs.size }
end

def render_status(board, white_label, black_label, move_t)
  mat   = material(board.piece_locations)
  adv   = mat > 0 ? "(+#{mat} white)" : mat < 0 ? "(#{mat} white)" : '(even)'
  mover = board.white_to_move ? white_label : black_label
  move_n = (board.moves.size / 2) + 1
  last   = board.moves.last || '—'
  puts board.render
  puts
  puts "  Move #{move_n}  |  Last: #{last}  |  #{adv}  |  #{move_t.round(2)}s"
  puts "  Next to move: #{mover}"
  puts "  PGN: #{board.to_pgn}" if board.moves.size <= 20
  puts
end

scores = { white: 0, black: 0, draw: 0 }

# 3-ply plays white in odd games, black in even games
NUM_GAMES.times do |g|
  three_is_white = g.even?
  white_label = three_is_white ? '3-ply (W)' : '4-ply (W)'
  black_label = three_is_white ? '4-ply (B)' : '3-ply (B)'
  white_depth = three_is_white ? 2 : 3
  black_depth = three_is_white ? 3 : 2

  board = Board.new

  system('clear')
  puts "=" * 50
  puts "  Game #{g + 1}/#{NUM_GAMES}:  #{white_label}  vs  #{black_label}"
  puts "=" * 50
  puts

  result = nil

  MAX_HALFMOVES.times do
    status = board.game_status
    unless status == :ongoing
      result = if status == :checkmate
                 board.white_to_move ? :black_wins : :white_wins
               else
                 :draw
               end
      break
    end

    depth = board.white_to_move ? white_depth : black_depth
    label = board.white_to_move ? white_label : black_label

    t0   = Time.now
    move = pick(depth, board)
    move_t = Time.now - t0

    break unless move
    board.make_move(algebraic: move)

    system('clear')
    puts "=" * 50
    puts "  Game #{g + 1}/#{NUM_GAMES}:  #{white_label}  vs  #{black_label}"
    puts "=" * 50
    puts
    render_status(board, white_label, black_label, move_t)
    puts "  #{label} played #{board.moves.last}  (#{move_t.round(2)}s)"
    puts
    sleep 0.3
  end

  result ||= :draw

  system('clear')
  puts "=" * 50
  puts "  Game #{g + 1}/#{NUM_GAMES}:  #{white_label}  vs  #{black_label}"
  puts "=" * 50
  puts
  puts board.render
  puts

  outcome_str = case result
                when :white_wins then "#{white_label} wins!"
                when :black_wins then "#{black_label} wins!"
                else "Draw (#{board.game_status})"
                end

  three_result = case result
                 when :white_wins then three_is_white ? '3-ply wins' : '4-ply wins'
                 when :black_wins then three_is_white ? '4-ply wins' : '3-ply wins'
                 else 'Draw'
                 end

  puts "  Result: #{outcome_str}"
  puts "  3-ply perspective: #{three_result}"
  puts
  puts "  Full PGN:"
  puts "  #{board.to_pgn}"
  puts

  case result
  when :white_wins then scores[:white] += 1
  when :black_wins then scores[:black] += 1
  else scores[:draw] += 1
  end

  if NUM_GAMES > 1
    puts "  Score after #{g + 1} game(s): White #{scores[:white]} – Draw #{scores[:draw]} – Black #{scores[:black]}"
    puts
    puts "  Press Enter for game #{g + 2}..." if g + 1 < NUM_GAMES
    $stdin.gets if g + 1 < NUM_GAMES
  end
end

if NUM_GAMES > 1
  puts
  puts "Final: White #{scores[:white]} – Draw #{scores[:draw]} – Black #{scores[:black]}"
end
