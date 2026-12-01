require_relative '../../support/native_room_harness'
require_relative '../../../games/uno'
require_relative '../../../lib/game_sounds'

# The 8-person deal can exhaust the stock without any special instructions
# or a handcrafted hand. Play only legal ordinary moves as the stock empties.
g = GameRoomGames::Uno.new
users = %w[Alice Bob Carol Dave Eve Fran Greg Hal]
options = g.table_creation_options('deck'=>'classic', 'maximum_optional_draws'=>20, 'buzzers'=>true)
h = NativeRoomHarness.new(game: g, users: users, options: options)
h.start
h.view(users.first).next_random_values = [1] * 16
ctx = GameRoomGames::ActionContext.new(random_source: GameRoomRandom::SeededSource.new(9), server_random: true,
  table_owner: users.first, now: 1_800_000_000)
h.submit(users.first, nil, context: ctx)
dry = normal = settled = false
190.times do
  r = h.replay(users.first)
  actor = r.current_player
  own = h.replay(actor)
  s = own.state
  legal = g.legal_actions(own, actor)
  empty = s[:draw_pile].empty? && s[:discard].size == 1
  number = legal.find { |a| a['action'] == 'play' && g.send(:card_number, a['card']) }
  draw = legal.find { |a| a['action'] == 'draw' }
  buzzer = legal.find { |a| a['action'] == 'play' && a['card'].start_with?('NB') }
  action = empty ? ((!dry && draw) || buzzer || number || draw) : draw || number
  assert(action, 'No ordinary move toward the stock boundary')
  h.submit(actor, action, replay: own, context: ctx)
  after = h.replay(actor)
  if empty && action == buzzer
    assert(after.state[:buzzer_active] && after.state[:discard].size == 2, 'Buzzer did not start with one recyclable card')
    last = users.last
    size = after.state[:hands].fetch(last).size
    users.each { |u| h.submit(u, {'kind'=>'command','action'=>'buzz'}, replay: h.replay(u), context: ctx) }
    final = h.replay(last)
    history = final.history.reverse.find { |e| e.key.start_with?('buzzer:') }
    assert(!final.state[:buzzer_active] && final.state[:hands].fetch(last).size == size+1, 'Actual one-card penalty not settled')
    assert(history.field == 'cards_drawn' && history.value == 1 && history.text.include?('1 card.'), 'History announced an undelivered card')
    settled = true
    break
  elsif action == draw
    n = after.state[:hands][actor].size - s[:hands][actor].size
    event = h.events(actor).last
    cues = GameRoomSounds.event_cue(game: g, event: event, before_replay: own, after_replay: after,
      repository: h.repositories.fetch(actor), viewer: users.last)
    assert(Array(cues).include?('draw') == n.positive?, 'The draw sound disagrees with cards actually received')
    dry ||= n.zero?
    normal ||= n.positive?
  end
end
assert(settled && normal && dry, 'Must exercise an ordinary draw, an empty draw, and the stock-limited buzzer settlement')
puts 'PASS UNO actual-card receipts: ordinary draw, silent empty stock, and a one-card buzzer penalty'
