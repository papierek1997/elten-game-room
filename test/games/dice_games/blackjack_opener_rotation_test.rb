require_relative '../../support/cat_head_tail'
require_relative '../../../games/blackjack_dice'

game = GameRoomGames::BlackjackDice.new
players = %w[Alice Bob Carol Dave]
repo = CatHeadTailRepository.new(players)
settings = {'scoring'=>'chips', 'starting_chips'=>10, 'stake'=>5, 'round_limit'=>3}
legacy = game.normalize_options(settings.merge('blackjack_betting_version'=>2))
fresh = game.game_start_options(settings, players: players)
[[fresh, %w[Carol Dave Bob], 'Carol'], [legacy, %w[Dave Bob Carol], 'Bob']].each do |options, third, winner|
  session = {'options'=>JSON.generate(options)}
  events = []
  add = ->(actor, action, value=''){events << cht_event(events.size+1, actor, action, value)}
  [players, players.rotate(1), third].each_with_index do |order, round|
    add.call('Alice', 'ante')
    view = game.replay(session, events, repo)
    assert(view.state[:auction][:order] == order, "Wrong opener: #{view.state[:auction][:order].inspect}")
    order.each { |actor| add.call(actor,'bet','check|0') if view.state[:chips][actor].positive? }
    order.each do |actor|
      low = round < 2 ? actor == 'Alice' : actor == 'Dave'
      add.call(actor, 'roll', low ? '5,6' : '6,6')
      add.call(actor, 'stand')
    end
    view = game.replay(session, events, repo)
    assert(view.accepted_events == events, 'A legal action was discarded')
    assert(view.state[:chips].values == [0,14,14,12], 'Wrong elimination') if round == 1
  end
  final = game.replay(session, events, repo)
  assert(final.winner == winner && final.state[:chips][winner] == 17, 'Odd chip went to the wrong winner')
  assert(final.state[:chips].values.sum == 40, 'Chip conservation failed')
end
puts 'PASS Blackjack Dice: next surviving opener and odd pot chip, unchanged older match'
