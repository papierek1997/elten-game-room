require_relative '../../support/new_games_fixture'

game = GameRoomGames::Poker.new
players = %w[Alice Bob Carol]
state = game.send(:initial_state, players, game.default_options)
state.update(phase: :betting, current_player: 'Bob', dealer_index: 0,
  hands: {'Alice'=>%w[AS AD], 'Bob'=>%w[KS KD], 'Carol'=>%w[QS QD]},
  community: %w[2C 4D 7H 9S TC], stacks: {'Alice'=>0, 'Bob'=>995, 'Carol'=>0},
  current_bet: 995, min_raise: 10, street_bets: {'Alice'=>995, 'Bob'=>10, 'Carol'=>0},
  contributions: {'Alice'=>995, 'Bob'=>10, 'Carol'=>0}, all_in: {'Alice'=>true}, folded: {'Carol'=>true})
view = GameRoomGames::Replay.new(players: players, state: state, current_player: 'Bob',
  accepted_events: [], history: [], draw: false)
choices = game.legal_actions(view, 'Bob')
assert(choices.map { |c| c['action'] } == %w[call fold] && choices.first['amount']==985,
  'A player can raise a side pot that nobody else can contest')
assert(game.action_for({'action'=>'raise','amount'=>995}, view, 'Bob').first == :invalid_bet &&
  game.action_for({'action'=>'all_in','amount'=>995}, view, 'Bob').first == :invalid_bet,
  'A stale shortcut can still submit a wager nobody can call')
assert(game.custom_game_shortcuts(view, 'Bob').none? { |s| %w[raise all_in].include?(s.action_name) },
  'The keyboard still offers an unmatchable raise')
state[:folded].delete('Carol'); state[:stacks]['Carol'] = 1
assert(game.legal_actions(view, 'Bob').any? { |c| c['action']=='raise' },
  'A third live stack must be able to contest a side pot')
state[:folded]['Carol'] = true
state[:stacks]['Bob'] = 985
assert(game.legal_actions(view, 'Bob').any? { |c| c['action']=='all_in' && c['amount']==985 },
  'A genuine all-in call disappeared with the unmatchable raise')

state.update(stacks: players.to_h { |p| [p,0] }, contributions: {'Alice'=>995,'Bob'=>1005,'Carol'=>0})
history = []
game.send(:showdown, state, 8, history)
text = history.find { |e| e.kind==:round_result }.text
assert(state[:stacks] == {'Alice'=>1990,'Bob'=>10,'Carol'=>0} && text.include?('Alice wins the whole pot: 1990') &&
  text.include?('Bob gets back 10') && !text.include?('side pot'), 'Returning your own chips is not winning a side pot')
state.update(stacks: players.to_h { |p| [p,0] }, contributions: {'Alice'=>15,'Bob'=>35,'Carol'=>35})
history = []
game.send(:showdown, state, 9, history)
text = history.find { |e| e.kind==:round_result }.text
assert(state[:stacks] == {'Alice'=>45,'Bob'=>40,'Carol'=>0} && text.include?('side pot 1') && !text.include?('gets back'),
  'A matched layer with one player still in the hand is a won side pot, not a refund')
state.update(stacks: players.to_h { |p| [p,0] }, contributions: {'Alice'=>20,'Bob'=>50,'Carol'=>20})
history = []
game.send(:award_uncontested, state, 'Bob', 10, history)
text = history.find { |e| e.kind==:round_result }.text
assert(state[:stacks].values == [0,90,0] && text.include?('receives 60 from the pot') && text.include?('Bob gets back 30'),
  'A fold must not turn a player\'s own unmatched chips into a claimed win')
puts 'PASS Poker: no raise without a respondent, genuine all-in calls, uncalled refund vs contested side pots'
