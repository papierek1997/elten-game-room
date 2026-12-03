require_relative '../../../content/languages'
require_relative '../../../content/quiz_pl_wikidata'
require_relative '../../support/quiz_editorial_baseline'

def assert(value, message); raise message unless value; end

questions = GameRoomContent.registry.pack('quiz.wikidata.pl').data.fetch('questions')
original = JSON.generate(questions)
pack = GameRoomContent.registry.pack('quiz.wikidata.pl')
before_december = QuizEditorialBaseline.before_december_3_review(questions)
november_edition = GameRoomContent::Pack.new(id: pack.id, kind: pack.kind, language_id: pack.language_id,
  title: pack.title, game_ids: pack.game_ids, version: 26, data: pack.data.merge('questions' => before_december))
assert(november_edition.checksum == '5afe99a5105e0b49becf0b53e8f396ebca62ecc35b276bd9e2f0962738e5106d',
  'December review modified content outside the six approved corrections')
november_29 = QuizEditorialBaseline.before_november_30_review(questions)
previous_pack = GameRoomContent::Pack.new(id: pack.id, kind: pack.kind, language_id: pack.language_id,
  title: pack.title, game_ids: pack.game_ids, version: 25, data: pack.data.merge('questions' => november_29))
assert(previous_pack.checksum == '6248b900a7da933e96261d18b41d15184a4cc862656cab8d7876a309cc119d80',
  'A change outside the six reviewed questions altered the November 19 edition')
restored = QuizEditorialBaseline.before_november_review(questions)
assert(JSON.generate(questions) == original, 'Editorial baseline mutated the released questions')
before_latest = QuizEditorialBaseline.before_november_19_review(questions)
assert(before_latest.size == 14976 && questions.size == before_latest.size + 11,
  'The November 19 additions or their historical boundary changed')
assert(restored.size == before_latest.size + 2, 'Rejected questions were not restored for the historical audit')
assert(restored.any? { |row| row['id'] == '1z10_281cbf9bc456d7ce' }, 'Missing historical spelling question')
assert(restored.find { |row| row['id'] == 'polqa_05662' }['correct'] == 'Gutenberg', 'Historical answer not restored')
latest = QuizEditorialBaseline.before_november_17_review(questions)
assert(latest.map { |row| row.except('prompt') } == before_latest.map { |row| row.except('prompt') },
  'The November 17 prompt review changed answers, provenance, IDs or order')
changes = JSON.parse(File.read(File.expand_path('../../fixtures/quiz/november_17_review.json', __dir__))).fetch('changes')
assert(changes.length == 6, 'The approved November 17 wording scope changed')
changes.each do |change|
  id = change.fetch('id')
  assert(latest.find { |row| row['id'] == id }.fetch('prompt') == change.fetch('before').fetch('prompt'),
    "Missing historical prompt: #{id}")
  altered = questions.map { |row| row['id'] == id ? row.merge('prompt'=>'Unapproved change') : row }
  begin
    QuizEditorialBaseline.before_november_17_review(altered)
    raise 'An unapproved later wording change was hidden'
  rescue RuntimeError => error
    raise unless error.message == "Unapproved quiz edit: #{id}.prompt"
  end
end
changed = Marshal.load(Marshal.dump(questions))
changed.find { |row| row['id'] == 'polqa_05662' }['correct'] = 'Unapproved change'
begin
  QuizEditorialBaseline.before_november_review(changed)
  raise 'Unapproved edit was hidden by the baseline'
rescue RuntimeError => error
  raise unless error.message == 'Unapproved quiz edit: polqa_05662.correct'
end
puts 'PASS historical quiz checks undo only approved edits without mutating current content or hiding new edits'
