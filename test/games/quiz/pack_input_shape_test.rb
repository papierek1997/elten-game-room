require 'json'
require 'open3'
require 'rbconfig'
require 'tmpdir'

Dir.mktmpdir('quiz-editorial-input-') do |dir|
  input, output = %w[questions.json quiz_example.rb].map { |name| File.join(dir, name) }
  script = File.expand_path('../../../tools/build-quiz-pack.rb', __dir__)
  build = ->(raw) {
    File.binwrite(input, raw)
    Open3.capture3(RbConfig.ruby, script, '--json', input, '--out', output,
      '--set-id', 'quiz.example', '--pack-id', 'quiz.example.en', '--title', 'Numbers', '--language', 'en')
  }
  row = {'category'=>'Numbers', 'level'=>'easy', 'prompt'=>'How many?', 'correct'=>'42', 'wrong'=>%w[15 20 30]}
  _, error, status = build.call(JSON.generate('pytania'=>[row]))
  raise error unless status.success?
  originals = Dir.glob(File.join(dir, '*.rb')).to_h { |path| [path, File.binread(path)] }
  cases = {
    'null' => 'no questions', '{' => 'invalid JSON:', '[null]' => 'question 1: expected a question object',
    JSON.generate([row, row.merge('prompt'=>['One?'])]) => 'question 2: prompt must be text',
    JSON.generate([row.merge('correct'=>false)]) => 'question 1: correct must be text',
    JSON.generate([row.merge('wrong'=>[{},'one','two'])]) => 'question 1: wrong must be a list',
    JSON.generate([row.merge('wrong'=>'three')]) => 'question 1: wrong must be a list',
    JSON.generate([row.merge('source'=>42)]) => 'question 1: source must be text'
  }
  cases.each do |raw, expected|
    _, diagnostic, status = build.call(raw)
    raise "Missing editorial diagnostic: #{diagnostic}" if status.success? || !diagnostic.include?(expected) || diagnostic.include?("from ")
    raise 'Invalid source replaced the previous question set' unless originals.all? { |path, bytes| File.binread(path) == bytes }
  end
end
puts 'Quiz author input: useful field errors, correct numeric text, preserved previous outputs'
