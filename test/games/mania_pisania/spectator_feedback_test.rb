# encoding: UTF-8
require_relative '../../support/room_interface'
require_relative '../../support/realtime_event_channel'

class TypingSpectatorSound
  attr_accessor :position, :volume, :value
  attr_reader :starts

  def initialize
    @starts = []
  end

  def opened?; true; end
  def length; 16.0; end
  def frequency; 44_100; end
  def frequency_attribute; self; end
  def playing?; @playing; end
  def play; @playing = true; @starts << [position, value, volume]; end
  def stop; @playing = false; end
end

class TypingSpectatorProgram < ChannelProgram
  attr_reader :effects, :tracks

  def initialize(name, settings)
    super(name)
    @settings, @effects, @tracks = settings, [], []
  end

  def read_json(path, default:); path == GameRoomTyping::Settings::STORE ? @settings : default; end
  def write_json(_path, _value); true; end
  def play_sound_from_asset(asset, **); @effects << asset; nil; end
  def create_sound_from_asset(_asset, **); TypingSpectatorSound.new.tap { |sound| @tracks << sound }; end
  def manage(_sound); end
  def release(resource, **options); options[:close] ? resource.stop : super(resource); end
end

class TypingSpectatorTable
  attr_reader :game, :replay, :members, :clients, :programs, :spoken, :sessions

  def initialize(variant)
    @now = 0.0
    @game = GameRoomGames::ManiaPisania.new
    @repository = InterfaceGameRepository.new
    @members = %w[Alice Bob Watcher]
    @row = {'options' => JSON.generate(game.normalize_options('variant' => variant, 'word_language' => 'en')),
      '__table_owner' => 'Alice', '__control_epoch' => 1}
    @commands = []
    @work, @event_work, @channels, @sessions = {}, {}, {}, {}
    @programs, @clients, @spoken, @relayed = {}, {}, {}, Hash.new(0)
    @replay = game.replay(@row, [], @repository)
    connect('Alice', 'none', error_speech: false, error_sounds: false)
    connect('Bob', 'none')
    connect('Watcher', 'characters_and_words', music_volume: 25)
    append('Alice', 'action' => 'start', 'round' => 0, 'seed' => 12)
  end

  def append(actor, action)
    GameRoomActionPayload.commands(game.id, action).each do |command|
      @commands << {'id' => @commands.length + 1, 'actor' => actor, 'action' => command.action, 'value' => command.value}
    end
    @replay = game.replay(@row, @commands, @repository)
    clients.each { |name, client| client.before_wait(@replay, name) }
  end

  def connect(name, echo, **settings)
    @members << name unless @members.include?(name)
    program = @programs[name] = TypingSpectatorProgram.new(name, {'typing_echo' => echo}.merge(settings.transform_keys(&:to_s)))
    @spoken[name] = []
    @work[name], @event_work[name] = ChannelWork.new, ChannelWork.new
    factory = lambda do |**options|
      @channels[name] = GameRoomTyping::SpectatorFeedback::Channel.new(**options, work: @work.fetch(name), event_work: @event_work.fetch(name))
    end
    client = @clients[name] = game.build_client(program, clock: -> { @now }, spectator_channel_factory: factory)
    client.define_singleton_method(:speak) { |text, **| @test_speech << text }
    client.instance_variable_set(:@test_speech, @spoken[name])
    client.bind_screen(session_id: 17, table_id: 22, owner: 'Alice', viewer: name, members: -> { @members })
    client.update_table_control(@row)
    client.before_wait(@replay, name)
    step_client(client)
    @work[name].finish
    step_client(client)
    if name != 'Alice'
      names = @sessions.keys + [name]
      session = ChannelSession.new(@sessions['Alice'].id, name, names)
      metadata = @programs['Alice'].endpoints.first.creates.first.fetch(:metadata)
      program.endpoints.first.enqueue(ChannelInvitation.new(session, metadata: metadata))
      step_client(client)
    end
    @work[name].finish
    step_client(client)
    @sessions[name] = @channels[name].instance_variable_get(:@session)
    @sessions.each_value do |session|
      known = session.participants.map(&:user)
      @sessions.keys.each_with_index do |member, index|
        session.participants << ChannelParticipant.new(index, member) unless known.include?(member)
      end
    end
  end

  def practice(name); @clients.fetch(name).instance_variable_get(:@practice); end

  def advance(frames = 4)
    frames.times do
      @now += 0.09
      @work.each_value { |work| work.finish if work.operation }
      @event_work.each_value { |work| work.finish if work.operation }
      @sessions.each do |name, session|
        sent = session.reliable_sent.to_a
        sent.drop(@relayed[name]).each do |data, recipients|
          recipients.each { |member| @sessions[member]&.deliver_event(name, data) }
        end
        @relayed[name] = sent.length
      end
      @clients.each_value(&:frame)
    end
  end

  def close; @clients.each_value(&:close); end

  private

  def step_client(client)
    @now += 0.05
    client.frame
  end
end

table = TypingSpectatorTable.new('words')
begin
  table.advance
  game, replay, clients, spoken = table.game, table.replay, table.clients, table.spoken
  word = table.practice('Alice').current_word
  assert(spoken['Watcher'] == [word], 'Observer did not hear the current word')
  assert(table.practice('Watcher').nil? && !game.surface_spec(replay, 'Watcher').enabled, 'Observing enabled the typing field')
  assert(game.custom_game_shortcuts(replay, 'Watcher').map(&:key) == %w[o 1 2], 'Seat shortcuts do not match player order')
  assert(game.custom_game_shortcuts(replay, 'Alice').none? { |shortcut| shortcut.key.match?(/\d/) }, 'Spectator keys captured player typing')
  eight = Struct.new(:state, :players).new(replay.state, %w[Alice Bob Carol Dan Eve Frank Greg Hana])
  assert(game.custom_game_shortcuts(eight, 'Watcher').map(&:key) == ['o', *('1'..'8')], 'Missing shortcuts for a full table')

  clients['Alice'].input('!')
  clients['Bob'].input('?')
  table.advance
  assert(spoken['Watcher'].last(2) == ['!', 'Errors: 1 of 5.'], 'Observer did not hear selected player’s character and error in order')
  assert(table.programs['Watcher'].effects == ['typing_error_1'], 'Observer did not hear the selected player’s error sound')
  assert(spoken['Alice'] == [word] && table.programs['Alice'].effects.empty?, 'Spectator settings affected the player')

  settings = clients['Watcher'].instance_variable_get(:@settings)
  settings.save('typing_echo' => 'words', 'error_speech' => false, 'error_sounds' => false)
  before = spoken['Watcher'].length
  word.each_char { |character| clients['Alice'].input(character) }
  clients['Alice'].input(' ')
  table.advance
  next_word = table.practice('Alice').current_word
  assert(spoken['Watcher'].drop(before) == [word, next_word], 'Word echo should speak the submitted word and then the new prompt')

  table.connect('Late', 'none')
  table.advance
  assert(spoken['Late'] == [next_word], 'Joining during play should speak the current prompt once')
  assert(table.sessions['Alice'].reliable_sent.all? { |_, recipients| (recipients - %w[Watcher Late]).empty? }, 'Typing leaked to another player')
  assert(table.sessions['Watcher'].reliable_sent.nil?, 'A spectator published typing feedback')

  clients['Watcher'].command('typing_watch_2')
  assert(spoken['Watcher'].last(2) == ['Perspective: Bob.', word], 'Seat 2 did not change listening perspective')
  clients['Watcher'].command('typing_observe_repeat')
  assert(spoken['Watcher'].last == word, 'Could not repeat the observed prompt')
  clients['Watcher'].command('typing_watch_8')
  assert(spoken['Watcher'].last == word, 'A vacant seat changed the listening perspective')
  before = spoken['Watcher'].length
  clients['Bob'].input('!')
  table.advance
  assert(spoken['Watcher'].length == before && table.programs['Watcher'].effects == ['typing_error_1'], 'Disabled error feedback was spoken or played')

  private_replay = Struct.new(:state, :players).new({phase: :active, round: 1, results: {},
    options: {'variant' => 'free', 'text' => 'own'}}, ['Alice'])
  assert(game.custom_game_shortcuts(private_replay, 'Watcher').empty?, 'Private writing offered live observation')
  clients['Watcher'].before_wait(private_replay, 'Watcher')
  table.advance
  assert(spoken['Watcher'].length == before, 'A private round kept the previous feed active')
ensure
  table.close
end

survival = TypingSpectatorTable.new('survival')
begin
  survival.advance
  track = survival.programs['Watcher'].tracks.fetch(0)
  assert(track.starts.length == 1 && track.starts.first.last == 0.25, 'Survival music did not use observer volume')
  survival.clients['Alice'].command('typing_finish')
  survival.advance
  assert(!track.playing? && survival.programs['Watcher'].effects.last == 'typing_endgame', 'Observer missed the end of Survival')
ensure
  survival.close
end
puts 'PASS Typoholism spectator feedback: authenticated peer stream, separate settings, seating shortcuts, late join, private text, Survival audio'
