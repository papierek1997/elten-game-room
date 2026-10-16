require 'json'
require 'tmpdir'
require_relative '../../support/host_source'
require_relative '../../support/ui'
require_relative '../../../tools/support/release_files'

module EltenAPI; end
require EltenTestHost.file('src/bootstrap.rb')
require EltenTestHost.file('src/eapi/resources.rb')
require EltenTestHost.file('src/eapi/program.rb')

module Log
  def self.debug(_message); end
  def self.info(_message); end
  def self.warning(message); warn message; end
end

module Dirs
  def self.apps; raise 'User profile access is forbidden in the reload test'; end
  def self.appsdata; raise 'User profile access is forbidden in the reload test'; end
end

module GameRoomReloadTest
  ROOT = File.expand_path('../../..', __dir__)

  def self.sources(package = nil)
    unless package
      paths = Dir.glob(File.join(ROOT, '{__app.rb,lib/**/*.rb,games/**/*.rb,content/**/*.rb}'))
      files = paths.to_h { |path| [path.delete_prefix(ROOT + '/'), File.binread(path)] }
      return [Programs::CodeManifestParser.parse(files.fetch('__app.rb'), '__app.rb'), files]
    end
    require 'zip'
    Programs::ProgramSigning.define_singleton_method(:developer_mode?) { true }
    Dir.mktmpdir('game-room-reload-', ENV.fetch('TMPDIR')) do |directory|
      path = File.join(directory, 'game-room.eltenapp')
      Zip::File.open(package) do |zip|
        manifest = JSON.parse(zip.read('__manifest.json')).fetch('payload')
        File.binwrite(path, zip.read(manifest.fetch('entry')))
      end
      parsed = Programs::EltenAppPackage.new(path)
      [parsed.manifest, parsed.code_files]
    end
  end

  def self.runtime(manifest, files, entry)
    runtime = Programs::Runtime.new(entry_id: entry, root: nil, manifest: manifest, virtual_files: files)
    runtime.define_singleton_method(:read_json) do |name, default: nil|
      raise "Unexpected settings read: #{name}" unless name == 'settings.json'
      default
    end
    runtime
  end

  def self.check(runtime, expected_form = nil)
    runtime.load_main
    ui = runtime.namespace.const_get(:GameRoomUI, false)
    raise 'HostForm no longer refers to the native host' unless ui::HostForm.equal?(::Form)
    raise 'Game Room form changed its superclass' unless ui::Form.superclass.equal?(::Form)
    raise 'Reload replaced a live form class' if expected_form && !ui::Form.equal?(expected_form)
    form = ui::Form.new([], program: nil, quiet: true)
    raise 'Loaded form cannot be instantiated' unless form.is_a?(::Form)
    klass = runtime.resolve_constant(runtime.manifest.main_class)
    raise 'Deathmatch is missing from the full runtime' unless klass::GAME_REGISTRY.ids.include?('deathmatch')
    [ui::Form, runtime.instance_variable_get(:@loaded).size]
  end
end

manifest, files = GameRoomReloadTest.sources(ARGV[0])
initial = GameRoomReloadTest.runtime(manifest, files, 'reload-old')
original_form, count = GameRoomReloadTest.check(initial)
puts "PASS full host Runtime load: #{count} source records"
original_instance = original_form.new([], program: nil, quiet: true)

3.times do |index|
  previous_verbose = $VERBOSE
  begin
    $VERBOSE = nil
    backend = initial.instance_variable_get(:@execution)
    Programs.with_runtime(initial) do
      backend.evaluate(files.fetch('lib/game_room_ui.rb'), initial.virtual_path('lib/game_room_ui.rb'))
    end
    form, reloaded = GameRoomReloadTest.check(initial, original_form)
  ensure
    $VERBOSE = previous_verbose
  end
  raise 'An existing form was detached' unless original_instance.is_a?(form)
  raise 'UI reload changed the dependency cache' unless reloaded == count
  puts "PASS repeated UI definition #{index + 1}: native superclass and live form preserved"
end

Programs.delete('reload-old', reason: :reload)
raise 'Host did not dispose the namespace' if EltenPrograms.const_defined?(manifest.namespace_name, false)

2.times do |index|
  fresh = GameRoomReloadTest.runtime(manifest, files, 'reload-clean')
  form, loaded = GameRoomReloadTest.check(fresh)
  raise 'A disposed form leaked into a new namespace' if form.equal?(original_form)
  raise 'Fresh load omitted startup dependencies' unless loaded == count
  Programs.delete('reload-clean', reason: :reload)
  puts "PASS clean host namespace replacement #{index + 1}: #{loaded} source records"
end

# Program.app_runtime is bound only AFTER load_main. Optional tools must use
# the loading runtime, not the still-unbound main class. Exercise binary
# virtual sources and native require_file, not ordinary require_relative.
unless ARGV[0]
  tool_files = Dir.glob(File.join(GameRoomReloadTest::ROOT, 'developer/*.rb')).to_h do |path|
    [path.delete_prefix(GameRoomReloadTest::ROOT + '/'), File.binread(path)]
  end
  raise 'Developer test fixture is incomplete' unless tool_files.keys.sort == GameRoomReleaseFiles::DEVELOPER_FILES.sort
  Programs::ProgramSigning.define_singleton_method(:developer_mode?) { true }
  fresh = GameRoomReloadTest.runtime(manifest, files.merge(tool_files), 'reload-with-tools')
  GameRoomReloadTest.check(fresh)
  scope = fresh.namespace
  klass = scope.const_get(:EltenGameRoom, false)
  raise 'Fixture prematurely bound the main class' if klass.app_runtime
  raise 'Optional entry point was skipped at startup' unless scope.const_defined?(:GameRoomDeveloper, false)
  tools = scope.const_get(:GameRoomDeveloper, false)
  raise 'Developer section was not registered for Deathmatch' unless klass.instance_method(:additional_deathmatch_settings_sections).owner == tools::ProgramSettings
  raise 'Obsolete global settings hook retained' if klass.method_defined?(:additional_settings_sections)
  Programs::ProgramSigning.define_singleton_method(:developer_mode?) { false }
  raise 'Developer section visible without an editable test table' unless klass.allocate.send(:additional_deathmatch_settings_sections, {}).empty?
  profile = klass.allocate.send(:deathmatch_test_profile)
  raise 'Explicit test tools depend on the host developer flag' unless profile == tools.table_profile({})
  Programs.delete('reload-with-tools', reason: :reload)
  fresh = GameRoomReloadTest.runtime(manifest, files, 'reload-without-tools')
  GameRoomReloadTest.check(fresh)
  raise 'Optional tools leaked into ordinary sources' if fresh.namespace.const_defined?(:GameRoomDeveloper, false)
  Programs.delete('reload-without-tools', reason: :reload)
  puts 'PASS native binary startup: explicit tools load before main-class binding; ordinary sources omit them'
end
