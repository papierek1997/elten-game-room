require_relative '../../support/game_option_editor_native'
require_relative '../../../lib/mania_pisania/option_fields'

saved = {}
app = NativeOptionTest::Program.new
app.define_singleton_method(:read_json) { |path, default:| Marshal.load(Marshal.dump(saved.fetch(path, default))) }
app.define_singleton_method(:write_json) { |path, value| saved[path] = Marshal.load(Marshal.dump(value)); true }
app.define_singleton_method(:update_json) do |path, default:, &operation|
  data = read_json(path, default:default)
  operation.call(data)
  write_json(path, data)
  data
end
build = -> { GameRoomTyping::TextLibrary.new(app) }
first = build.call
title = 'Ł' * 110
source = first.import_text("An\u00a0orchard.", title:title)
other = first.import_text('An orchard.', title:'Other')
first.save_progress(source, 'position'=>1)
options = {'variant'=>'free', 'text'=>'pasted'}.merge(GameRoomTyping::TextSelection.describe(source, first.fetch(source)))
editor = GameRoomTyping::OptionFields.new(app, options)
result = editor.prepare(options.merge('minutes'=>3))
errors = []
errors << 'editing minutes changed book or title' unless result['text_id'] == source &&
  build.call.fetch(other)['title'] == 'Other' && build.call.fetch(source)['title'] == title
fresh = build.call
added = fresh.import_text('New text.', title:'New')
fresh.reset_progress(source)
first.save_progress(source, 'position'=>2)
errors << 'lost a simultaneous import' unless build.call.fetch(added)
errors << 'stale game undid reset' unless build.call.progress_for(source).empty?
errors << 'stale retry got through' if first.save_progress(source, 'position'=>3)
lost = build.call
fresh.remove(added)
errors << 'obsolete save resurrected a deleted book' if lost.save_progress(added, 'position'=>1) || build.call.fetch(added)
first.save_progress(other, 'position'=>1)
errors << 'progress on another book was blocked' unless build.call.progress_for(other)['position'] == 1
editor.fields[0].set_text('New title')
renamed = editor.prepare(options)
errors << 'explicit rename changed the original text' unless renamed['text_id'] == source &&
  renamed['text_title'] == 'New title' && build.call.fetch(other)['title'] == 'Other'
%w[reset reimport].each do |change|
  item = "Read this after #{change}."
  id = build.call.import_text(item)
  stale = build.call
  active = build.call
  active.save_progress(id, 'position'=>1)
  if change == 'reset'
    active.reset_progress(id)
  else
    active.remove(id)
    active.import_text(item)
  end
  errors << "old game overwrote #{change}" if stale.save_progress(id, 'position'=>2)
  errors << "nonempty progress after #{change}" unless build.call.progress_for(id).empty?
  errors << "new progress after #{change} failed" unless active.save_progress(id, 'position'=>3) &&
    build.call.progress_for(id) == {'position'=>3}
end
app.define_singleton_method(:update_json) do |path, default:, &operation|
  operation.call(read_json(path, default:default))
  false
end
begin
  first.reset_progress(other)
  errors << 'unsuccessful write was reported as success'
rescue IOError
  errors << 'failed reset mutated memory or disk' unless [first, build.call].all? { |l| l.progress_for(other)['position'] == 1 }
end
raise errors.join('; ') unless errors.empty?
puts 'PASS Original pasted source and simultaneous library changes'
