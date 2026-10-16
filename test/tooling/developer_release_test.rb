require 'tmpdir'
require_relative '../../tools/support/release_files'
require_relative '../../tools/stage-release'
require_relative '../../tools/support/translation_extractor'

def assert(value, message); raise message unless value; end
repo = File.expand_path('../..', __dir__)
ordinary = GameRoomReleaseFiles.files(repo)
explicit = GameRoomReleaseFiles.files(repo, developer_tools: true)
assert(ordinary.grep(%r{\Adeveloper/}).empty?, 'Ordinary release contains developer tools')
assert(explicit - ordinary == GameRoomReleaseFiles::DEVELOPER_FILES.sort, 'Explicit opt-in contains the wrong extra files')
assert(!GameRoomReleaseFiles.allowed?('developer/private.rb', developer_tools: true), 'Arbitrary diagnostics admitted')
assert(ordinary.include?('lib/deathmatch/test_match.rb'), 'Ordinary clients cannot recognize test tables')
assert(ordinary.include?('lib/deathmatch/test_progression.rb'), 'Ordinary clients cannot simulate test XP')
assert(ordinary.include?('lib/deathmatch/training_bot.rb') && explicit.include?('lib/deathmatch/training_bot.rb'), 'Training bot is not included in every Deathmatch edition')
translatable = GameRoomTranslationExtractor.source_files(repo).grep(%r{\Adeveloper/})
assert(translatable == GameRoomReleaseFiles::DEVELOPER_FILES.sort, 'Optional source labels omitted from translation updates')
messages = translatable.flat_map do |path|
  GameRoomTranslationExtractor.extract_source(File.read(File.join(repo, path), encoding: 'UTF-8'), path: path)
end
assert(messages.any? { |message| message[:msgid] == 'Developer' }, 'Developer category label was not extracted')
Dir.mktmpdir('pgd') do |folder|
  source = File.join(folder, 's')
  FileUtils.mkdir_p(source)
  (GameRoomReleaseFiles::REQUIRED_FILES + GameRoomReleaseFiles::DEVELOPER_FILES).each do |relative|
    path = File.join(source, relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, relative == 'manifest.json' ? '{}' : '# fixture')
  end
  stable = File.join(folder, 'o')
  testing = File.join(folder, 'd')
  GameRoomReleaseStage.run(source: source, destination: stable)
  GameRoomReleaseStage.run(source: source, destination: testing, developer_tools: true)
  assert(!File.exist?(File.join(stable, 'developer')), 'Default staging copied tools')
  assert(File.file?(File.join(testing, 'developer/entry.rb')), 'Explicit staging omitted entry point')
  assert(GameRoomReleaseFiles.snapshot(testing) != GameRoomReleaseFiles.snapshot(testing, developer_tools: true), 'Inventory cannot distinguish test tools')
end
puts 'PASS ordinary package excludes editor; explicit staging includes only three allowlisted files; shared test runtime is always present'
