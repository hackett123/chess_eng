require_relative 'board'
require_relative 'fen_reader'

# Interactive game loop. Run with: ruby app/repl.rb [FEN string]
board = ARGV[0] ? FenReader.read_from_str(ARGV[0]) : Board.new

RESULT_MESSAGES = {
  checkmate:          'Checkmate!',
  stalemate:          'Stalemate — draw.',
  draw_50_move:       'Draw by 50-move rule.',
  draw_repetition:    'Draw by threefold repetition.',
  draw_insufficient:  'Draw — insufficient material.',
}.freeze

puts board.show
puts

loop do
  status = board.game_status
  if status != :ongoing
    puts RESULT_MESSAGES[status]
    puts board.to_pgn
    break
  end

  side = board.white_to_move ? 'White' : 'Black'
  print "#{side} to move: "
  input = gets&.chomp
  break if input.nil? || input == 'quit'

  begin
    board.make_move(algebraic: input)
    puts board.show
    puts
  rescue RuntimeError => e
    puts "Illegal move: #{e.message}"
  end
end
