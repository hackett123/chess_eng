Opening = Struct.new(:eco, :name, :moves)

class OpeningBook
  OPENINGS_DIR = File.expand_path('../../res/openings', __FILE__).freeze

  def initialize(data_dir = OPENINGS_DIR)
    @openings = []
    Dir.glob(File.join(data_dir, '*.tsv')).sort.each do |path|
      File.foreach(path) do |row|
        parts = row.chomp.split("\t", 3)
        next if parts[0] == 'eco' || parts.length < 3
        moves = parse_pgn(parts[2])
        @openings << Opening.new(parts[0], parts[1], moves) unless moves.empty?
      end
    end
  end

  # Returns "ECO Name" of the longest opening line that is a prefix of the given moves.
  def current_name(moves)
    clean_moves = clean(moves)
    best = nil
    @openings.each do |o|
      next if o.moves.length > clean_moves.length
      next unless clean_moves.first(o.moves.length) == o.moves
      best = o if best.nil? || o.moves.length > best.moves.length
    end
    best ? "#{best.eco} #{best.name}" : nil
  end

  # Returns true if the given move sequence is a prefix of at least one known opening line.
  # If opening_filter is set, only considers lines from that opening.
  def in_book?(moves, opening_filter: nil)
    clean_moves = clean(moves)
    return true if clean_moves.empty?
    @openings.any? do |o|
      next false if opening_filter && !o.name.downcase.include?(opening_filter.downcase)
      o.moves.length >= clean_moves.length && o.moves.first(clean_moves.length) == clean_moves
    end
  end

  # Returns candidate next moves from the book for the current position.
  # If opening_filter is set, restricts strictly to lines from that opening — no fallback.
  def next_moves(moves, opening_filter: nil)
    clean_moves = clean(moves)
    candidates = @openings.select do |o|
      next false if opening_filter && !o.name.downcase.include?(opening_filter.downcase)
      o.moves.length > clean_moves.length &&
        o.moves.first(clean_moves.length) == clean_moves
    end
    candidates.map { |o| o.moves[clean_moves.length] }.uniq
  end

  private

  def clean(moves)
    moves.map { |m| m.delete('+#') }
  end

  def parse_pgn(pgn)
    pgn.gsub(/\d+\.\s*/, '').split.map { |m| m.delete('+#') }
  end
end
