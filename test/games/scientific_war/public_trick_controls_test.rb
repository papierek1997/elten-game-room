require_relative '../../support/scientific_war_control'
f = ScientificWarControlFixture.new(bots: 0, watcher:true)
game = f.game
shortcut = -> { game.game_shortcuts(f.replay('Watcher'), 'Watcher').find { |s| s.key == 'l' && s.modifiers == [:control] }.message }
empty = 'No trick has been completed in this deal.'
assert(shortcut.call == empty, 'The observer learned a card before commitment')
%w[Alice Bob].each { |p| f.choose(p) }
reveal = {'kind'=>'command','action'=>'reveal'}
f.act('Bob', 'Bob', reveal)
assert(shortcut.call == empty, 'The observer learned an individual reveal before the whole trick was public')
f.act('Alice', 'Alice', reveal)
view = f.replay('Watcher')
rows = view.accepted_events.select { |e| e['action']=='reveal' }
expected = rows.map { |e| game.send(:playing_card_label, e['value'].split(':').last) }.join(', ')
assert(shortcut.call.start_with?(expected + '.'), 'The public result does not contain both cards')
game.trick_speech_preferences = -> { {'compact_trick_speech'=>true} }
spoken = game.describe_event_for_display(rows.last, f.repositories['Watcher'], view, 'Watcher')
assert(spoken.include?(expected), 'Simultaneous reveals still speak individual names in compact mode')
puts 'PASS Scientific War spectator can read a resolved trick but never a partial reveal'
