require_relative 'board'
require_relative 'fen_reader'
require_relative 'evaluator'
require_relative 'opening_book'
require 'time'
require 'fileutils'

# Play against the computer.
# Usage:
#   ruby app/play.rb                      — you play White, random book line
#   ruby app/play.rb black                — you play Black, random book line
#   ruby app/play.rb "Ruy Lopez"          — you play White, engine plays Ruy Lopez
#   ruby app/play.rb black "Sicilian"     — you play Black, engine plays Sicilian
#   ruby app/play.rb [FEN]                — start from a custom position (no book)
#
# After the game the PGN is saved to games/YYYY-MM-DD_HH-MM.pgn

human_white  = true
fen          = nil

ARGV.each do |arg|
  if arg.casecmp('black').zero?
    human_white = false
  elsif arg.count('/') >= 3
    fen = arg
  end
end

opening_parts = ARGV.reject { |a| a.casecmp('black').zero? || a.count('/') >= 3 }
opening_name  = opening_parts.empty? ? nil : opening_parts.join(' ')
ARGV.clear

board = fen ? FenReader.read_from_str(fen) : Board.new
book  = OpeningBook.new

# Book play is disabled when starting from a custom position.
in_book = fen.nil?

RESULT_MESSAGES = {
  checkmate:         'Checkmate!',
  stalemate:         'Stalemate — draw.',
  draw_50_move:      'Draw by 50-move rule.',
  draw_repetition:   'Draw by threefold repetition.',
  draw_insufficient: 'Draw — insufficient material.',
}.freeze

human_side  = human_white ? 'White' : 'Black'
engine_side = human_white ? 'Black' : 'White'

def show_position(board, book, in_book, human_side:, engine_side:, notice: nil)
  system('clear')
  puts "You play #{human_side}  |  Engine plays #{engine_side}"
  puts notice unless notice.nil? || notice.empty?
  puts board.render
  if in_book
    name = book.current_name(board.moves)
    puts "  Opening: #{name}" if name
  end
  puts
end

opening_notice = opening_name ? "Requested line: #{opening_name}" : "No opening specified — picking randomly from book."
show_position(board, book, in_book, human_side:, engine_side:, notice: opening_notice)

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

      notice = nil
      if in_book && !book.in_book?(board.moves, opening_filter: opening_name)
        in_book = false
        notice = "* Out of opening book after: #{board.moves.last}"
      end

      show_position(board, book, in_book, human_side:, engine_side:, notice:)
    rescue RuntimeError => e
      puts "Illegal move: #{e.message}"
    end

  else
    notices = []
    move = nil

    if in_book
      candidates = book.next_moves(board.moves, opening_filter: opening_name)
      if candidates.any?
        move = candidates.sample
      else
        in_book = false
        notices << "* Engine is out of opening book."
      end
    end

    unless move
      move = Evaluator.best_move(
        piece_locations:   board.piece_locations,
        white_to_move:     board.white_to_move,
        en_passant_square: board.en_passant_square,
        legal_castles:     board.legal_castles
      )
    end

    if move
      board.make_move(algebraic: move)
      notices << "Engine plays: #{board.moves.last}"

      if in_book && !book.in_book?(board.moves, opening_filter: opening_name)
        in_book = false
        notices << "* Out of opening book after: #{board.moves.last}"
      end

      show_position(board, book, in_book, human_side:, engine_side:, notice: notices.join("\n"))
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
