require_relative 'board'
require_relative 'fen_reader'
require_relative 'evaluator'
require 'time'
require 'fileutils'

# Play against the computer.
# Usage:
#   ruby app/play.rb          — you play White, computer plays Black
#   ruby app/play.rb black    — you play Black, computer plays White
#   ruby app/play.rb [FEN]    — start from a custom position (you play White)
#
# After the game the PGN is saved to games/YYYY-MM-DD_HH-MM.pgn

human_white = true
fen = nil

if ARGV[0]
  if ARGV[0].downcase == 'black'
    human_white = false
  else
    fen = ARGV[0]
  end
end

board = fen ? FenReader.read_from_str(fen) : Board.new

RESULT_MESSAGES = {
  checkmate:         'Checkmate!',
  stalemate:         'Stalemate — draw.',
  draw_50_move:      'Draw by 50-move rule.',
  draw_repetition:   'Draw by threefold repetition.',
  draw_insufficient: 'Draw — insufficient material.',
}.freeze

human_side  = human_white ? 'White' : 'Black'
engine_side = human_white ? 'Black' : 'White'
puts "You are #{human_side}. Engine plays #{engine_side}."
puts board.show
puts

loop do
  status = board.game_status
  if status != :ongoing
    puts RESULT_MESSAGES[status]
    break
  end

  your_turn = board.white_to_move == human_white

  if your_turn
    print "Your move: "
    input = gets&.chomp
    break if input.nil? || input.strip == 'quit'

    begin
      board.make_move(algebraic: input.strip)
      puts board.show
      puts
    rescue RuntimeError => e
      puts "Illegal move: #{e.message}"
    end
  else
    move = Evaluator.best_move(
      piece_locations: board.piece_locations,
      white_to_move:   board.white_to_move,
      en_passant_square: board.en_passant_square,
      legal_castles:   board.legal_castles
    )

    if move
      puts "Engine plays: #{move}"
      board.make_move(algebraic: move)
      puts board.show
      puts
    else
      puts 'Engine has no legal moves.'
      break
    end
  end
end

pgn = board.to_pgn
puts "\nPGN: #{pgn}"

FileUtils.mkdir_p('games')
filename = "games/#{Time.now.strftime('%Y-%m-%d_%H-%M')}.pgn"
File.write(filename, pgn + "\n")
puts "Game saved to #{filename}"
