require_relative 'deathmatch_session'

module DeathmatchLMSTest
  class Harness < DeathmatchSessionTest::Harness
    attr_reader :announcements

    def add(name, **options)
      super
      @announcements ||= {}
      messages = @announcements[name] = []
      clients.fetch(name).define_singleton_method(:announce_progress) { |text, **_args| messages << text }
    end

    def initialize(**options)
      super(**options.merge(options: {'mode' => 'lms', 'round_limit' => 5}.merge(options.fetch(:options, {}))))
      advance(60)
    end

    def until_state(message, count: 250, seconds: 0.04, execute: true, &condition)
      count.times do
        return if condition.call
        advance(seconds: seconds, execute: execute)
      end
      assert(condition.call, message)
    end

    def hit(killer, victim, execute: true)
      engine = clients.fetch(owner).engine
      shooter, target = engine.players.values_at(killer, victim)
      assert(shooter.health > 0 && target.health > 0, 'Lethal-shot fixture needs living players')
      engine.players.each_with_index do |player, seat|
        player.x, player.y = 28, 18 + seat * 0.1
      end
      shooter.x, shooter.y, shooter.angle = 4, 4, 0
      target.x, target.y, target.shield_left, target.health = 4, 8, 0, 7
      advance(5, execute: execute)
      before = engine.kill_sequence
      name = replay.players.fetch(killer)
      surfaces.fetch(name).controls[:fire] = true
      until_state('Input did not produce a real engine kill', execute: execute) { engine.kill_sequence > before }
      surfaces.fetch(name).controls[:fire] = false
      advance(5, execute: execute)
      if execute
        until_state('Runner did not accept the real kill') { room.replay(owner).state[:kill_sequence] == before + 1 }
      end
    end

    def respawn(seat)
      until_state('Player did not respawn after eight seconds', count: 90, seconds: 0.1) do
        clients.fetch(owner).engine.players[seat].health > 0
      end
      advance(5)
    end

    def end_round(winner: 0, victim: 1)
      3.times do |index|
        hit(winner, victim)
        respawn(victim) if index < 2
      end
      until_state('Runner did not seal the completed round') { replay.state[:round_phase] == :intermission }
    end

    def join_game(name)
      assert(surfaces.fetch(name).on_deathmatch_command.call('join'), 'Join command was refused')
      until_state('Runner did not accept late entrant') do
        current = room.replay(name)
        game.active_player_index(current, name) && game.pending_score_reset(current.state).nil?
      end
      advance(5)
    end

    def transfer_to(name)
      native = room.view(owner)
      native.transfer_ownership(native.participants.find { |person| person.user == name })
      @runner.close
      @owner = name
      @runner = runner_for(room, name)
      refresh
      advance(60)
    end

    def assert_agreement
      views = clients.keys.map { |name| room.replay(name).to_h }
      assert(views.uniq.length == 1, 'Native clients disagree about accepted events, lives, phase, scores or winner')
    end
  end
end
