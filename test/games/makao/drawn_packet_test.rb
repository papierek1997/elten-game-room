require_relative '../../support/makao_positions'

game = GameRoomGames::Makao.new
players = %w[Alice Bob Carol]
repo = NewGames116Repository.new(players)
selection = ->(*cards) { {'kind'=>'card_packet', 'action'=>'play', 'cards'=>JSON.generate(cards)} }
%w[simple joker].each do |profile|
  state = playing_makao_state(game, players, {'profile'=>profile}, current:'Alice',
    hands:{'Alice'=>%w[8H 9S TH], 'Bob'=>%w[KC], 'Carol'=>%w[2C]}, top:'9H')
  state[:draw_pile] = %w[9D 7D 6H 5H]
  event = {'id'=>2, 'actor'=>'Alice', 'action'=>'draw', 'value'=>''}
  assert(game.send(:apply_draw, state, event, 'Alice', repo, []), 'Voluntary draw rejected')
  view = makao_replay(state)
  assert(view.current_player == 'Alice' && state[:hands]['Alice'].last == '9D', 'Missing post-draw decision')
  state[:hands]['Alice'] << '6S' # A later catch can append cards without changing which one was drawn.
  choices = game.legal_actions(view, 'Alice')
  packets = choices.select { |x| x['action'] == 'play' }.map { |x| JSON.parse(x['cards']) }
  assert(!packets.empty? && packets.all? { |cards| cards.include?('9D') }, 'An older card alone was offered')
  assert(packets.include?(%w[9S 9D]) && packets.include?(%w[9D 9S]), 'The drawn card was forced into one position')
  assert(choices.any? { |x| x['action']=='pass' }, 'Ending the turn must stay possible')
  old = selection.call('8H')
  status, plan = game.action_for(old, view, 'Alice')
  assert(status == :drawn_card_required && !plan, 'Old playable card passed the input boundary')
  before = Marshal.dump(state)
  assert(!game.send(:apply_play, state, event.merge('action'=>'play','value'=>'8H|'), 'Alice', repo, []) &&
    Marshal.dump(state) == before, 'Replaying a rejected old card changed the game')
  assert(game.send(:apply_play, state, event.merge('action'=>'play','value'=>'9S,9D|'), 'Alice', repo, []),
    'A legal packet with the fresh card last was rejected')
  assert(!state[:drawn_this_turn] && !state.key?(:response_card_index), 'Draw restriction survived this turn')
end
puts 'PASS Makao: only the drawn card or a packet containing it can be played; ending the turn stays available'
