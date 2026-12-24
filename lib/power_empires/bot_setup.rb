# frozen_string_literal: true
require_relative '../game_room_ui'
require_relative '../game_participants'
module GameRoomPowerEmpires
  module BotSetup
    using GameRoomLocalization::Translations
    def self.change(program,row,state,action,participant)
      return unless program.send(:editable_table_state?,state)
      return if action==:bot_difficulty && !GameRoomParticipants.includes?(state.room.bots,participant)
      game=state.game
      previous=state.room.table['game_options'].to_s
      options=game.options_from_json(previous)
      choices=game.bot_difficulty_choices
      level=game.bot_difficulty(options,participant)
      index=GameRoomUI.choose_index(_('Difficulty level'),choices.map(&:last),program:program,
        index:choices.index { |pair| pair.first==level } || 0)
      return unless index.is_a?(Integer) && index.between?(0,choices.size-1)
      level=choices[index].first
      current=program.send(:load_room_state,row,title:_('Updating table'),force:true)
      repository=program.instance_variable_get(:@games)
      unless program.send(:editable_table_state?,current) &&
          current.session_id(repository)==state.session_id(repository) &&
          current.room.table['game_options'].to_s==previous &&
          current.room.participants==state.room.participants
        program.send(:alert,_('The table changed while you were editing. Open its settings again.'))
        return
      end
      result=program.send(:run_network_task,_('Saving table settings')) do
        if action==:add_bot
          program.instance_variable_get(:@lobby).add_bot(row,snapshot:current.room) do |table,who,bots|
            JSON.generate(game.with_bot_difficulty(game.options_from_json(table['game_options']),who,level,players:bots))
          end
        else
          updated=game.with_bot_difficulty(options,participant,level,players:current.room.bots)
          program.instance_variable_get(:@transport).change_game_options(table:current.room.table,
            options:JSON.generate(updated),expected_options:previous,expected_session_id:current.session_id(repository))
        end
      end
      status=result.respond_to?(:status) ? result.status : result
      program.send(:alert,_('This table is full.')) if status==:full
      program.send(:alert,_('This table is no longer available.')) if status==:closed
      program.send(:alert,_('Create a new table to add named computers.')) if status==:old_room
      program.send(:alert,_('The table changed while you were editing. Open its settings again.')) if status==false
      result
    end
  end
end
