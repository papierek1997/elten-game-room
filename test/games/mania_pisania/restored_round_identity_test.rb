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
    assert_equal(:save_game, host.pending_screen_action(current))
    assert(game.save_ready?(current))
  ensure
    clients.each_value(&:close)
  end
end
puts 'PASS typing restore: reopening directly into a later round and saving again, solo and multiplayer'
