require_relative '../../support/private_card_games'
require_relative '../../../games/biblios'

class CountedBibliosView < GameRoomGames::Biblios
  attr_accessor :rows
  private def apply_replay_event(...)
    self.rows = rows.to_i + 1
    super
  end
end

game = GameRoomGames::Biblios.new
h, runners = PrivateCardGamesTest.create(game,users:%w[Alice Bob],options:{'penalty'=>'full'},random_values:Array.new(16,8))
begin
  8.times do
    PrivateCardGamesTest.tick(h,runners)
    actor = h.replay('Alice').current_player
    next unless actor
    move = game.legal_actions(h.replay(actor),actor).first
    PrivateCardGamesTest.submit(h,runners,actor,move)
    12.times do
      PrivateCardGamesTest.tick(h,runners)
      break unless game.send(:private_waiting?,h.replay(actor).state)
    end
  end
  model = CountedBibliosView.new
  views = h.users.to_h do |name|
    repo = h.repositories.fetch(name)
    snapshot = repo.snapshot_for(h.session,read_only:true)
    [name, [snapshot.session,snapshot.events,repo]]
  end
  check = lambda do |args|
    s,events,repo = args
    expected = GameRoomGames::Biblios.new.replay(s,Array.new(events),repo)
    got = model.replay(s,events,repo)
    assert_equal(expected,got,'Cold and native Biblios views differ')
    got
  end
  alice,bob = h.users.map { |name| views.fetch(name) }
  assert(alice[1].size > 10 && alice[1].owned?, 'Expected a real immutable multi-move test log')
  original = check.call(alice)
  original.state[:hands]['Alice'] << 'local mutation'
  model.rows = 0
  again = check.call(alice)
  assert_equal(0,model.rows,'An unchanged native view replayed old rules')
  assert(!again.state[:hands]['Alice'].include?('local mutation'), 'A caller changed the cached hand')
  assert_equal('Bob',check.call(bob).state[:private_viewer])
  assert(check.call(bob).state[:hands]['Alice'].all? { |c| GameRoomPrivateCardLedger.hidden?(c) || again.state[:private_public].include?(c) },
    'Reading another account through the same instance gave it foreign cards')
  check.call(alice)
  model.rows = 0
  corrected = alice[0].merge('__private_draws'=>{})
  assert(!alice[0].fetch('__private_draws').empty?, 'Need private material for this control')
  check.call([corrected,alice[1],alice[2]])
  assert(model.rows.positive?, 'Changed account material reused an unchanged stack view')
  model.rows = 0
  check.call([alice[0],alice[1].dup,alice[2]])
  assert(model.rows.positive?, 'A writable native log used a retained private view')
ensure
  runners.each_value(&:close)
end

ordinary = NativeRoomHarness.new(game:game,users:%w[Alice Bob])
ordinary.start
opening = GameRoomGames::ActionContext.new(session_id:ordinary.session['__id'],table_id:ordinary.table['__id'],
  now:1_000,random_source:GameRoomRandom::SeededSource.new(83))
ordinary.submit('Alice',context:opening)
observer = CountedBibliosView.new
repo = ordinary.repositories.fetch('Alice')
snap = repo.snapshot_for(ordinary.session,read_only:true)
initial = observer.replay(snap.session,snap.events,repo)
ordinary.submit(initial.current_player,game.legal_actions(initial,initial.current_player).first)
next_snap = repo.snapshot_for(ordinary.session,read_only:true)
observer.rows = 0
updated = observer.replay(next_snap.session,next_snap.events,repo)
assert_equal(1,observer.rows,'An ordinary append replayed the preceding deal')
assert_equal(game.replay(next_snap.session,Array.new(next_snap.events),repo),updated)
observer.rows = 0
assert_equal(updated,observer.replay(next_snap.session,next_snap.events,repo))
assert_equal(0,observer.rows)
assert(!initial.state[:private_cards] && !updated.state[:private_cards], 'An ordinary game gained private hands')
puts 'PASS Biblios public append and private exact view, independent hands, corrected draws, raw fallback'
