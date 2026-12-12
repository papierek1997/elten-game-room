require_relative '../../support/game_option_editor_native'
require_relative '../../support/sequence_random'
require_relative '../../support/assertions'
require_relative '../../../lib/saved_game_archive'
require_relative '../../../lib/mania_pisania/client'
include GameRoomTest::Assertions

game = GameRoomGames::ManiaPisania.new
program = NativeOptionTest::Program.new
repo = GameRoomSavedGameArchive::ReplayRepository.new
[%w[Alice], %w[Alice Bob]].each do |players|
  rng = GameRoomRandom::SequenceSource.new([1,2,3,4,9,10,11,12])
  vault = HiddenSubmissions::Vault.new(HiddenSubmissions::MemoryStorage.new)
  opts = game.table_creation_options('variant'=>'words','input'=>'keyboard','word_language'=>'en','rounds'=>3)
  session = {'__id'=>83, '__players'=>players, '__table_owner'=>players.first, 'options'=>JSON.generate(opts)}
  events = []
  context = GameRoomGames::ActionContext.new(session_id:83, hidden_submissions:vault, table_owner:'Alice', random_source:rng)
  read = -> { game.replay(session, events, repo) }
  post = lambda do |who, selection|
    status, plan = game.action_for(selection, read.call, who, context:context)
    assert_equal(:ok, status)
    plan.events.each { |cmd| events << {'id'=>events.size + 1, 'actor'=>who, 'action'=>cmd.action, 'value'=>cmd.value} }
    read.call
  end
  client_for = lambda do |who|
    client = GameRoomTyping::Client.new(program, game, checkpoint_vault:vault)
    client.bind_screen(session_id:83, table_id:19, owner:'Alice', viewer:who, members:-> { players })
    client.update_table_control(session)
    client
  end
  post.call('Alice', {'action'=>'start'})
  players.each do |who|
    post.call(who, {'action'=>'result','round'=>1,'result'=>{'words'=>0,'errors'=>5,'levels'=>0,
      'elapsed_ms'=>1200,'wpm'=>0.0,'assisted'=>false}})
  end
  assert_equal(:between, read.call.state[:phase])
  session['__event_id_base'] = events.last.fetch('id')
  new_round = post.call('Alice', {'action'=>'start'})
  assert(new_round.round_timing.first > session.fetch('__event_id_base'))
  clients = players.to_h { |who| [who, client_for.call(who)] }
  begin
    clients.each { |who,c| c.before_wait(new_round, who) }
    assert(clients.values.all? { |c| c.instance_variable_get(:@practice)&.errors == 0 })
    host = clients.fetch('Alice')
    host.prepare_save(new_round, context:context)
    if players.length > 1
      pending_id = host.context_data.fetch('typing_save_action')['save_id']
      practice = host.instance_variable_get(:@practice)
      assert(practice.paused?, 'The requesting player was not paused')
      host.before_wait(new_round, 'Alice')
      assert_equal(pending_id, host.context_data.fetch('typing_save_action')['save_id'])
      session['__table_owner'] = 'Bob'
      host.before_wait(read.call, 'Alice')
      assert(!practice.paused? && host.context_data.empty?, 'The old host was left paused by an unsent save')
      session['__table_owner'] = 'Alice'
      host.before_wait(new_round,'Alice')
      host.prepare_save(new_round, context:context)
      assert(host.context_data.fetch('typing_save_action')['save_id'] != pending_id, 'Reused an obsolete save')
      begin_save = host.context_data.fetch('typing_save_action')
      post.call('Alice', begin_save)
      cancelled = post.call('Alice', begin_save.merge('action'=>'save_cancel'))
      host.before_wait(cancelled, 'Alice')
      assert(!practice.paused? && host.context_data.empty?, 'Save cancellation between snapshots left the UI paused')
      host.prepare_save(cancelled, context:context)
    end
    current = post.call('Alice', host.context_data.fetch('typing_save_action'))
    clients.each do |who,c|
      c.before_wait(current, who)
      pending = c.context_data
      assert(!pending.key?('typing_save_action'), 'A fresh save was mistaken for the archived pause')
      if players.size > 1
        context.local_data = pending
        selected = game.automatic_action(current, who, context:context)
        assert_equal('checkpoint', selected.fetch('action'))
        current = post.call(who, selected)
      end
    end
    changed = current.dup
    changed.state = current.state.merge(saving: current.state[:saving].merge(id:'a'*32))
    assert(!host.pending_screen_action(changed), 'A different save opened the stale request dialog')
    assert(!host.prepare_save(changed, context:context), 'A different save was accepted by an older request')
    assert_equal(:save_game, host.pending_screen_action(current))
    assert(game.save_ready?(current))
    host.before_wait(changed, 'Alice')
    host.save_finished(false)
    assert(!host.context_data.key?('typing_save_action'), 'A failed save cancelled someone else’s save')
    if players.length > 1
      # On restore both players already provided their checkpoints. Transfer
      # ownership twice before the automatic resume can leave the UI.
      host.update_table_control(session.merge('__event_id_base'=>events.last.fetch('id')))
      host.before_wait(current, 'Alice')
      assert_equal('save_resume', host.context_data.dig('typing_save_action','action'))
      changed.state = current.state.merge(owner:'Bob')
      host.before_wait(changed, 'Alice')
      assert(!host.context_data.key?('typing_save_action'))
      host.before_wait(current, 'Alice')
      assert_equal('save_resume', host.context_data.dig('typing_save_action','action'))
    end
  ensure
    clients.each_value(&:close)
  end
end
puts 'PASS typing restore: reopening directly into a later round and saving again, solo and multiplayer'
