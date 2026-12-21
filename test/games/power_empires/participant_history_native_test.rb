# frozen_string_literal: true
require_relative '../../support/duck_challenge_native'
require_relative '../../../lib/game_screen'
require_relative '../../../lib/game_history_view'
require_relative '../../../lib/table_history_projection'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
DuckChallengeNativeDriver.new

screen=GameScreen.allocate
client=Object.new
client.define_singleton_method(:chronological_local_history?) { true }
screen.instance_variable_set(:@game_client,client)
projection=->(rows) { GameRoomHistory::TableProjection.new([],{},rows,true,previous:nil).entries }
activity=[[1,1,0,:chat,'Before the defeat']]
local=[GameRoomHistory::Entry.new(text:'Anusiak defeated.',category: :game)]
merge=-> { screen.send(:merge_local_client_history,projection.call(activity),local) }
assert_equal(['Before the defeat','Anusiak defeated.'],merge.call.map(&:text))
history=GameRoomHistory::View.new(header:'History')
history.replace_entries(merge.call.map(&:text));history.index=1
chat=EditBox.new('Chat',text:'My draft',quiet:true)
form=GameRoomUI::Form.new([history,chat],index:1,quiet:true)
SpeechOutput.reset
activity<<[2,2,0,:chat,'After the defeat']
10.times { history.replace_entries(merge.call.map(&:text)) }
assert_equal(['Before the defeat','Anusiak defeated.','After the defeat'],history.items)
assert_equal(1,history.index)
assert_equal(1,form.index)
assert_equal('My draft',chat.text)
assert(SpeechOutput.calls.empty?,'Chronology refresh interrupted the player')
nav=GameRoomHistory::Navigator.new
assert_equal('After the defeat',nav.move(merge.call,-1),'An old defeat remained the newest entry')
assert_equal('Anusiak defeated.',nav.move(merge.call,-1))

# Native stack sequences, not random record identifiers, determine order.
activity<<[900,0,0,:chat,'Late arrival of earlier history']
assert_equal('Late arrival of earlier history',merge.call.first.text)
local<<GameRoomHistory::Entry.new(text:'Another participant defeated.',category: :game)
assert_equal('Another participant defeated.',merge.call.last.text)
assert_equal(1,merge.call.count { |entry|entry.text=='Anusiak defeated.' })
local.clear;merge.call
activity<<[3,3,0,:chat,'Next battle']
local<<GameRoomHistory::Entry.new(text:'New defeat',category: :game)
assert_equal('New defeat',merge.call.last.text)

# Other games keep their existing local-record presentation.
screen.instance_variable_set(:@game_client,Object.new)
assert_equal('New defeat',merge.call.last.text)
puts 'Private defeat chronology: native order, repeated refresh, navigation, focus, draft, reset and other games.'
