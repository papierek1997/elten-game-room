require_relative '../support/settings_widget'

class Form
  class << self; attr_accessor :personal_settings_driver; end
  def wait
    Form.personal_settings_driver.call(self)
    nil # A native wait is not a Save result.
  end
end
def alert(text, *); $personal_settings_alerts << text; end

%w[darts audio_ball axel_pong krowa mania_pisania scrabble].each do |id|
  program = EltenGameRoom.allocate
  game = EltenGameRoom::GAME_REGISTRY.build(id)
  state, files, speech, writes = {}, {}, [], []
  refused = false
  $personal_settings_alerts = []
  program.define_singleton_method(:read_json) { |name, default:| files.fetch(name, default) }
  program.define_singleton_method(:write_json) do |name, contents|
    writes << name
    raise Errno::ENOSPC if refused
    files[name] = contents
  end
  program.define_singleton_method(:game_room_settings) { state }
  program.define_singleton_method(:update_game_room_settings) do |&block|
    writes << 'settings.json'
    raise Errno::ENOSPC if refused
    block.call(state)
  end
  program.define_singleton_method(:speak) { |msg| speech << msg }
  program.define_singleton_method(:alert) { |msg| $personal_settings_alerts << msg }
  program.define_singleton_method(:current_server_tables) { nil }
  program.define_singleton_method(:background_music) { nil }
  chat = EditBox.new('Chat', text:'unsent')
  focus = []
  chat.define_singleton_method(:focus) { |*| focus << header }
  layout = Struct.new(:form).new(GameRoomUI::Form.new([chat]))
  callback = GameRoomParticipantMenu.settings_callback(game, program:program)
  run = -> { GameRoomParticipantMenu.run_personal_settings(layout,chat,callback) }
  if id == 'scrabble'
    2.times { run.call }
    assert(speech.size==2 && speech.uniq.size==2 && focus.empty?, 'Toggle was muted or followed by a focus announcement')
    next
  end
  [:cancel,:refuse,:save].each do |stage|
    refused = stage==:refuse
    before = writes.size
    focus.clear; $personal_settings_alerts.clear
    Form.personal_settings_driver = lambda do |form|
      button = stage==:cancel ? form.cancel_button : form.accept_button
      button.trigger(:press)
    end
    saved = run.call
    assert((!!saved)==(stage==:save) && focus==[stage==:save ? 'Settings saved. Chat' : 'Chat'] &&
      chat.header=='Chat' && chat.text=='unsent', "#{id} #{stage}: incorrect acknowledgement")
    assert(writes.size-before==(stage==:cancel ? 0 : 1) && $personal_settings_alerts.size==(stage==:refuse ? 1 : 0),
      "#{id} #{stage}: incorrect writes or failure alerts")
  end
end
puts 'PASS local game settings acknowledge only actual saves and do not interrupt a non-modal toggle'
