require_relative "../support/widget"
worker = WidgetManualWorker.new
rows = [WidgetSnapshot.new(table: {'__id'=>1}), WidgetSnapshot.new(table: {'__id'=>2})]
selected, active, calls, said = rows[0], true, 0, []
value = {status: :ready, players: ['Żaneta'], observers: ['Bob']}
reader = GameRoomTableRosterReader.new(loader: ->(_) { calls += 1; value }, selected: -> { selected },
  id_for: ->(s) { s.table['__id'] }, active: -> { active }, speaker: ->(s) { said << s }, worker: worker)
assert(reader.request && !reader.request, 'Duplicate request queued')
worker.finish; reader.update
assert(calls == 1 && said == ['Players: Żaneta. Observers: Bob.'], 'Roster formatting wrong')
reader.request; selected = rows[1]; worker.finish; reader.update
assert(said.size == 1, 'Late reply read for other table')
reader.request; reader.invalidate; selected = rows[0]; selected = rows[1]; worker.finish; reader.update
assert(said.size == 1, 'Leave and return accepted stale reply')
reader.request; active = false; worker.finish; reader.update
assert(said.size == 1, 'Blur spoke over other field')
active = true; value = {status: :unavailable}; reader.request; worker.finish; reader.update
assert(said.last.include?('unavailable'), 'Unknown list treated empty')
value = {status: :ready, players: [], observers: []}; reader.request; worker.finish; reader.update
assert(said.last == 'No players at this table.', 'Known empty list wrong')
reader.request; reader.close; worker.finish; reader.update
assert(said.last == 'No players at this table.', 'Closed view spoke')
assert(!reader.request, 'Closed view started new work')
# A newer explicit request survives the previous fetch or an undrained result,
# but not a subsequent move/blur without another explicit request.
[false,true].each do |already_ready|
  rows = (1..3).map { |id| WidgetSnapshot.new(table:{'__id'=>id}) }
  selected = rows.first; reads=[]; speech=[]; w=WidgetManualWorker.new
  details=GameRoomTableRosterReader.new(loader: ->(s) { id=s.table['__id']; reads << id; {status: :ready, players:[id.to_s], observers:[]} },
    selected: ->{selected}, id_for: ->(s){s.table['__id']}, active: ->{true}, speaker: ->(s){speech << s}, worker:w)
  details.request
  w.finish if already_ready
  [rows[1],rows[2]].each { |s| selected=s; details.invalidate; assert(details.request, 'New explicit request was dropped') }
  assert(!details.request, 'Duplicate queued request')
  w.finish unless already_ready
  details.update; assert(speech.empty?, 'Spoke the obsolete response')
  w.finish; details.update
  assert(reads==[1,3] && speech==['Players: 3.'], 'Reader did not coalesce to exactly the last request')
  details.request; selected=rows.first; details.invalidate; details.request; details.invalidate
  w.finish; details.update
  assert(reads==[1,3,3] && !w.busy? && speech.size==1, 'Invalidated pending read was fetched or spoken')
  details.close
end
puts 'PASS roster reader: one request, Unicode, generations, selection, blur, unavailable, empty, close'
