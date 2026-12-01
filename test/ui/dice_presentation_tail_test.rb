require_relative '../support/room_interface'
require_relative '../support/session_runner'
require_relative '../../lib/presentation_replay'

# Native transport/repository log shape. Rerendering a later roll may not
# traverse all earlier actions or repeatedly announce the preceding turn.
[GameRoomGames::Farkle.new, GameRoomGames::Yahtzee.new].each do |game|
  players = %w[Alice Bob]
  options = game.id=='farkle' ? {'score_limit'=>10000, 'entry_minimum'=>0, 'turn_minimum'=>0} : {'matches'=>3}
  h = NativeRoomHarness.new(game:game, users:players, options:game.table_creation_options(options))
  h.start
  repo = h.repositories.fetch('Alice')
  ctx = GameRoomGames::ActionContext.new(random_source:GameRoomRandom::SeededSource.new(8301),server_random:true,table_owner:'Alice')
  projection = -> { s=repo.snapshot_for(h.session,read_only:true); [s,game.replay(s.session,s.events,repo)] }
  s, replay = projection.call
  presentation = GameRoomPresentationReplay.new(game, repo)
  100.times do |index|
    actor = replay.current_player
    legal = game.legal_actions(replay, actor, context:ctx)
    chosen = legal.find { |a| %w[bank score].include?(a['action']) } || legal.max_by { |a| a['indices'].to_s.split(',').length }
    if chosen['action']=='roll'
      n = game.id=='yahtzee' ? 5 : replay.state[:dice_remaining]
      n = 6 unless n && n.positive?
      h.view(actor).next_random_values = Array.new(n) { |j| j.zero? ? 1 : 2+(index+j)%5 }
    end
    status, plan = game.action_for(chosen,replay,actor,context:ctx)
    assert(status==:ok, "Unexpected move in #{game.id}")
    h.as(actor) { h.repositories.fetch(actor).append_events(session:h.session,sequence:repo.next_sequence(h.session,s.events),events:plan.events,actor:actor) }
    previous=replay
    s,replay=projection.call
    next unless index>=98
    row=replay.accepted_events.last
    if index==98
      presentation.remember(s.session,replay)
      next
    end
    assert(replay.accepted_events.direct_append_of?(previous.accepted_events), 'Fixture did not append to an owned log')
    prefix_reads=0;entry_id_reads=0
    measure=TracePoint.new(:call,:c_call) do |ev|
      prefix_reads+=1 if ev.method_id==:take && ev.self.is_a?(GameRoomSnapshot::EventLog)
      entry_id_reads+=1 if ev.method_id==:event_id && ev.self.is_a?(GameRoomGames::HistoryEntry)
    end
    frames, words=measure.enable do
      [presentation.transitions(s.session,replay,[row]), game.describe_event_for_display(row,repo,replay,actor,surface_state:{})]
    end
    id=repo.event_id(row)
    expected=replay.history.select { |entry| entry.event_id==id }.map(&:text)
    assert(frames.fetch(id).map { |v| v.accepted_events.size } == [99,100] && Array(words)==expected, "Wrong transition/messages for #{game.id}")
    assert(prefix_reads.zero? && entry_id_reads<=12,"#{game.id} rescanned a played match: #{prefix_reads}/#{entry_id_reads}")
  end
end
puts 'PASS late native Farkle and Yahtzee presentation: unchanged speech and transitions, no scan of the played match'
