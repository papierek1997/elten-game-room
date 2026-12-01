# encoding: UTF-8
require_relative '../../support/game_option_editor_native'
require_relative '../../support/sequence_random'
require_relative '../../../lib/saved_game_archive'
require_relative '../../../lib/mania_pisania/client'

game = GameRoomGames::ManiaPisania.new
vault = HiddenSubmissions::Vault.new(HiddenSubmissions::MemoryStorage.new)
repo = GameRoomSavedGameArchive::ReplayRepository.new
program = NativeOptionTest::Program.new
options = game.table_creation_options('variant'=>'free', 'text'=>'own', 'input'=>'keyboard', 'minutes'=>0)
session = {'__id'=>45, '__players'=>['Alice'], '__table_owner'=>'Alice', 'options'=>JSON.generate(options)}
events = []
context = ->(s) { GameRoomGames::ActionContext.new(session_id:s['__id'], hidden_submissions:vault,
  table_owner:'Alice', random_source:GameRoomRandom::SequenceSource.new([1]*4)) }
post = lambda do |s, action|
  replay = game.replay(s,events,repo)
  status, plan = game.action_for(action,replay,'Alice',context:context.call(s))
  raise 'Unaccepted command' unless status == :ok
  plan.events.each { |cmd| events << {'id'=>events.size+1, 'actor'=>'Alice', 'action'=>cmd.action, 'value'=>cmd.value} }
  game.replay(s,events,repo)
end
client_for = lambda do |s|
  client = GameRoomTyping::Client.new(program,game,checkpoint_vault:vault)
  client.bind_screen(session_id:s['__id'],table_id:15,owner:'Alice',viewer:'Alice',members:->{ ['Alice'] })
  client.update_table_control(s)
  client.define_singleton_method(:covered?) { false }
  client.define_singleton_method(:announce) { |*, **| false }
  client
end
replay = post.call(session,{'kind'=>'command','action'=>'start'})
client = client_for.call(session)
client.before_wait(replay,'Alice')
practice = client.instance_variable_get(:@practice)
prefix = 'Zażółć gęślą. ' * 400 # bigger than the public multiplayer checkpoint limit
(prefix + 'pół').each_char { |ch| practice.input(ch) }
client.prepare_save(replay,context:context.call(session))
replay = post.call(session,client.context_data.fetch('typing_save_action'))
client.before_wait(replay,'Alice')
raise 'Not ready to save' unless game.save_ready?(replay)
archive = JSON.parse(JSON.generate(game.saved_private_data(replay,context:context.call(session))))
raise 'Private writing leaked' if JSON.generate(events).include?('Zażółć') || archive['checkpoint'].key?('written_text')
fresh = session.merge('__id'=>46, '__event_id_base'=>300)
restored = game.replay(fresh,events,repo)
game.restore_private_data(restored,archive,context:context.call(fresh))
other = client_for.call(fresh)
other.before_wait(restored,'Alice')
other.before_wait(post.call(fresh,other.context_data.fetch('typing_save_action')),'Alice')
continued = other.instance_variable_get(:@practice)
raise 'Text or score lost on a new client' unless continued.display_buffer == prefix + 'pół' && continued.engine.correct_words == 800
continued.input(' ')
raise 'Cannot continue the restored sentence' unless continued.display_buffer == prefix + 'pół '
[nil, 8, 'x' * (GameRoomTyping::TextLibrary::MAX_BYTES+1), "\xff".b.force_encoding('UTF-8')].each do |bad|
  begin
    game.validate_saved_private_data(restored,archive.merge('written_text'=>bad))
    raise 'Invalid private text accepted'
  rescue ArgumentError
    # Do not publish, store or truncate invalid/private over-limit input.
  end
end
puts 'PASS solo writing: real save/resume commands, private long Unicode transcript, partial word and invalid input'
