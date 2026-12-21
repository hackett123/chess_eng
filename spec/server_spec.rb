require 'rack/test'
require 'json'
require_relative '../app/server'

RSpec.describe 'Chess API' do
  include Rack::Test::Methods

  def app = Sinatra::Application

  let(:json_headers) { { 'CONTENT_TYPE' => 'application/json' } }

  before do
    header 'HOST', 'localhost'
    $state = init_game
  end

  # ── GET /api/state ─────────────────────────────────────────────────────────

  describe 'GET /api/state' do
    it 'returns 200 with all required fields' do
      get '/api/state'
      expect(last_response.status).to eq(200)
      body = JSON.parse(last_response.body)
      expect(body).to include('pieces', 'white_to_move', 'human_white',
                              'status', 'moves', 'last_move')
    end

    it 'starts with white to move and no moves' do
      get '/api/state'
      body = JSON.parse(last_response.body)
      expect(body['white_to_move']).to be true
      expect(body['moves']).to be_empty
    end
  end

  # ── POST /api/move ──────────────────────────────────────────────────────────

  describe 'POST /api/move' do
    it 'accepts a valid algebraic pawn push' do
      post '/api/move', { move: 'e4' }.to_json, json_headers
      expect(last_response.status).to eq(200)
      body = JSON.parse(last_response.body)
      expect(body['moves']).to eq(['e4'])
    end

    it 'returns from/to in last_move derived from the algebraic notation' do
      post '/api/move', { move: 'e4' }.to_json, json_headers
      body = JSON.parse(last_response.body)
      expect(body['last_move']).to eq('from' => 'e2', 'to' => 'e4')
    end

    it 'returns last_move for a knight move' do
      post '/api/move', { move: 'Nf3' }.to_json, json_headers
      body = JSON.parse(last_response.body)
      expect(body['last_move']).to eq('from' => 'g1', 'to' => 'f3')
    end

    it 'flips white_to_move after a successful move' do
      post '/api/move', { move: 'e4' }.to_json, json_headers
      body = JSON.parse(last_response.body)
      expect(body['white_to_move']).to be false
    end

    it 'returns 422 for an illegal move' do
      post '/api/move', { move: 'e5' }.to_json, json_headers
      expect(last_response.status).to eq(422)
      body = JSON.parse(last_response.body)
      expect(body).to have_key('error')
    end

    it 'returns 422 for nonsense notation' do
      post '/api/move', { move: 'Zz9' }.to_json, json_headers
      expect(last_response.status).to eq(422)
    end

    it 'returns 422 for a move that is not the current player\'s turn (moving a black piece)' do
      post '/api/move', { move: 'e5' }.to_json, json_headers
      expect(last_response.status).to eq(422)
    end

    it 'accepts castling notation' do
      # Clear kingside: e4 e5 Nf3 Nc6 Bc4 Bc5
      %w[e4 e5 Nf3 Nc6 Bc4 Bc5].each do |m|
        post '/api/move', { move: m }.to_json, json_headers
      end
      post '/api/move', { move: 'O-O' }.to_json, json_headers
      expect(last_response.status).to eq(200)
      body = JSON.parse(last_response.body)
      expect(body['last_move']).to eq('from' => 'e1', 'to' => 'g1')
    end

    it 'does not mutate state on an illegal move' do
      post '/api/move', { move: 'Zz9' }.to_json, json_headers
      get '/api/state'
      body = JSON.parse(last_response.body)
      expect(body['moves']).to be_empty
      expect(body['white_to_move']).to be true
    end
  end

  # ── POST /api/new_game ──────────────────────────────────────────────────────

  describe 'POST /api/new_game' do
    before do
      post '/api/move', { move: 'e4' }.to_json, json_headers
    end

    it 'resets the board' do
      post '/api/new_game', { human_color: 'white', opening: '', fen: '' }.to_json, json_headers
      body = JSON.parse(last_response.body)
      expect(body['moves']).to be_empty
      expect(body['white_to_move']).to be true
    end

    it 'sets human_white to false when playing black' do
      post '/api/new_game', { human_color: 'black', opening: '', fen: '' }.to_json, json_headers
      body = JSON.parse(last_response.body)
      expect(body['human_white']).to be false
    end
  end
end
