require_relative '../../../lib/game_surfaces/specifications'
require 'json'
require_relative '../../../games/three_five_eight'

def assert(value, message); raise message unless value; end
class QuotaVariantRepository
  def initialize(players); @players = players; end
  def players_for(_session); @players; end
  def actor_of(event, _session = nil); event.fetch('actor'); end
  def event_id(event); event.fetch('id'); end
end

game = GameRoomGames::ThreeFiveEight.new
%w[classic mizerka four].zip([3,3,4]).each do |variant, count|
  options = game.normalize_options('variant'=>variant)
  assert(game.maximum_players_for_options(options) == count, "#{variant}: wrong seats at a normal table")
  assert(game.tournament_capabilities(options: options)[:player_counts] == [count], "#{variant}: wrong tournament seats")
  exchange = game.option_definitions.find { |field| field.key == 'card_exchange' }
  assert(game.option_visible?(exchange, options) == (variant != 'mizerka'), "#{variant}: wrong exchange control")
end
assert(game.default_options == game.normalize_options('variant'=>'classic'), 'Choosing the default changed classic tournament identities')
%w[mizerka four].each do |variant|
  players = variant == 'four' ? %w[A B C D] : %w[A B C]
  repo = QuotaVariantRepository.new(players)
  options = game.normalize_options('variant'=>variant)
  session = {'options'=>JSON.generate(options)}
  events = []
  replay = game.replay(session, events, repo)
  offer_count = draw_count = 0
  max_round = variant == 'four' ? 12 : 18
  while replay.state[:phase] != :finished
    raise 'unbounded match' if events.size > 2000
    state = replay.state
    if [:awaiting_deal, :round_complete].include?(state[:phase])
      dealer = state[:dealer_index] ? (state[:dealer_index]+1)%players.size : 0
      action, actor, value = 'deal', players.first, "#{state[:round]+1}|#{dealer}|#{(state[:round]+1).to_s(16).rjust(32,'0')}"
    else
      actor = replay.current_player
      actions = game.legal_actions(replay, actor)
      assert(!actions.empty?, "#{variant}: no move in #{state[:phase]}")
      if state[:phase] == :quota_discard
        if state[:round] == 1
          (players + ['Observer']).each do |viewer|
            surface = game.surface_spec(replay, viewer)
            if viewer == actor
              assert(surface.parts.last.surface.commands.map(&:id) == ['quota_draw'], 'Active player cannot finish the talon exchange')
            else
              zone = surface.zones.first
              assert(zone.header == 'Your hand', 'A waiting player was told to discard cards')
              assert(zone.cards.empty?, 'Observer can see a hand') if viewer == 'Observer'
            end
          end
        end
        # Exercise 7 then 5 then 1 replacements in the first round, including
        # the boundary where drawing must finish before the next selection.
        limit = {players[1]=>7,players[2]=>5,players[0]=>1}.fetch(actor)
        choice = state[:quota_discard_count] >= limit ? actions.last : actions.first
      else
        choice = actions.first
      end
      before = Marshal.dump(state)
      status, plan = game.action_for(choice, replay, actor)
      assert(status == :ok, "#{variant}: rejected legal move #{choice}")
      assert(Marshal.dump(state) == before, 'action planning mutated the reducer')
      action, value = plan.events.first.action, plan.events.first.value
      offer_count += 1 if action == 'exchange'
      draw_count += 1 if action == 'quota_draw'
      game.surface_spec(replay, actor)
    end
    events << {'id'=>events.size+1,'actor'=>actor,'action'=>action,'value'=>value}
    replay = game.replay(session, events, repo)
    if action == 'deal'
      opening = replay.history.last.text
      assert(opening.include?(replay.state[:chooser]), 'Deal announcement omitted the player choosing the contract')
      assert(!opening.include?('six cards') && !opening.include?('of 18'), 'Four-player opening announced classic rules') if variant == 'four'
    end
    assert(replay.accepted_events.size == events.size, "#{variant}: refused #{action} in #{state[:phase]}")
    assert(replay.state[:scores].values.sum.zero?, 'scores are not conserved')
    if replay.state[:phase] == :playing
      all = replay.state[:hands].values.flatten + replay.state[:discards] + replay.state[:kitty] +
        replay.accepted_events.reverse.take_while { |event| event['action'] != 'deal' }.select { |event| event['action'] == 'play' }.map { |event| event['value'] }
      # The four-player variant has no duplicated stock; mizerka consumes it.
      assert(all.uniq.size == 52 && all.size == 52, 'card conservation failed')
    end
  end
  assert(replay.state[:round] == max_round, 'wrong match length')
  assert(offer_count > 0, 'four-player exchange was never exercised') if variant == 'four'
  assert(draw_count == 54, 'mizerka did not allow every player to exchange') if variant == 'mizerka'
  assert(game.options_error(options, player_count: players.size).nil?, 'valid count refused')
  assert(game.options_error(options, player_count: players.size == 4 ? 3 : 4), 'invalid count accepted')
end

# Internet example: W holds A9872 hearts; N offers 5, S offers 3.
# N receives A and S receives 9, regardless of the order offers arrived.
state = game.send(:initial_state, %w[N E S W], game.normalize_options('variant'=>'four'))
state.merge!(phase: :exchanging, current_player: 'N', chooser: 'E', dealer_index: 1,
  hands: {'N'=>%w[5H], 'E'=>[], 'S'=>%w[3H], 'W'=>%w[AH 9H 8H 7H 2H]},
  quota_offers: [], quota_obligations: {['N','W']=>1,['S','W']=>1})
repo = QuotaVariantRepository.new(state[:players])
[['N','exchange','W|5H'],['S','exchange','W|3H'],['W','return','AH'],['W','return','9H']].each_with_index do |(actor,action,value),i|
  event = {'id'=>i+1,'actor'=>actor,'action'=>action,'value'=>value}
  assert(game.send(:apply_replay_event,state,event,{},repo,[]), 'published competing offer example refused')
end
assert(state[:hands]['N'] == ['AH'] && state[:hands]['S'] == ['9H'], 'wrong priority for competing offers')
puts 'PASS mizerka 18 deals, four-player 12 deals, surfaces, conservation, published exchange example'
