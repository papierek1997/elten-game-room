# frozen_string_literal: true
require_relative 'base'
require_relative '../lib/game_action_payload'
require_relative '../lib/table_control'

module GameRoomGames
  class PowerEmpires < Base
    using GameRoomLocalization::Translations
    include PublicHistoryAnnouncements
    BEGIN_ACTION = 'power_empires_begin'
    HANDOFF_ACTION = 'power_empires_referee'
    END_ACTION = 'power_empires_result'
    RESULT_DATA_ACTION = 'power_empires_result_data'
    ResultEventReader = Struct.new(:repository) do
      def actor_of(event,session)
        event['__insertion_user'] || repository.actor_of(event,session)
      end
    end
    private_constant :ResultEventReader
    SKIRMISH = ->(options) { options['mode'] == 'skirmish' }

    def id; 'power_empires'; end
    def name; 'Power Empires'; end
    def short_description; _('Build a settlement, train an army and command it by sound.'); end
    def maximum_players; GameRoomTableControl::MAX_SEATS; end
    def supports_bots?; true; end
    def supports_bot_move_delay?; false; end
    def background_client?; true; end
    def audio_game?; true; end
    def recording_audio_kind; 'power_empires'; end
    def player_spatial_audio?; true; end
    def supports_saved_games?; false; end
    def shortcut_features; []; end
    def tournament_execution_kind; :realtime; end
    def tournament_capabilities(options: {}); super.merge(player_counts: [].freeze).freeze; end
    def rule_sections; generated_rule_sections; end
    def assignment_type(size)
      return super unless size==1
      require_relative '../lib/power_empires/alliances'
      GameRoomPowerEmpires::Alliances
    end
    def team_size(options, player_count:); normalize_options(options)['team_size']; end
    def option_definitions
      require_relative '../lib/power_empires/map_catalog'
      [
        choice('mode', _('Game mode'), [['skirmish', _('Skirmish')], ['campaign', _('Campaign')], ['design', _('Map design')]]),
        choice('map', _('Battle map'), GameRoomPowerEmpires::MapCatalog.choices(maximum_players), SKIRMISH),
        choice('speed', _('Game speed'), [[0.5,_('Slow (0.5×)')],[1,_('Normal (1×)')],
          [2,_('Fast (2×)')],[4,_('Very fast (4×)')]], nil, default:1),
        choice('team_size', _('Teams'), [[0, _('Free for all')], [2, _('Teams of two')], [1, _('Custom alliances')]], SKIRMISH),
        choice('spectator_view', _('Spectator view'), [[false,_('Without viewing')],[true,_('With viewing')]], SKIRMISH),
        choice('time_pressure', _('Time pressure'), time_pressure_choices, SKIRMISH, default:0)
      ]
    end
    def time_pressure_choices
      require_relative '../lib/power_empires/time_pressure'
      GameRoomPowerEmpires::TimePressure::CHOICES.map do |n|
        [n,n.zero? ? _('Off') : n_('Draw after %{count} minute without fighting or progress','Draw after %{count} minutes without fighting or progress',n) % {count:n}]
      end
    end
    def notification_option_keys(options)
      keys=%w[map speed team_size spectator_view]
      options.is_a?(Hash) && options['time_pressure'].to_i.positive? ? keys+%w[time_pressure] : keys
    end
    def bot_difficulty_choices
      [['easy',_('Easy')],['normal',_('Normal')],['hard',_('Hard')]]
    end
    def normalize_options(values)
      normalize_bot_options(values,super)
    end
    # Reading one row in the waiting room must not rebuild every map choice.
    # Use the same validation for raw options and the full table configuration.
    private def normalize_bot_options(values,result={})
      source=values.is_a?(Hash) ? values : {}
      legacy=source['difficulty'] || source[:difficulty]
      result['difficulty']=%w[easy normal hard].include?(legacy) ? legacy : 'easy'
      levels=source['bot_difficulties'] || source[:bot_difficulties]
      result['bot_difficulties']=levels.is_a?(Hash) ? levels.first(maximum_players).to_h.filter_map do |who,level|
        [who.downcase,level] if who.is_a?(String) && who.bytesize<=256 && GameRoomParticipants.bot?(who) && %w[easy normal hard].include?(level)
      end.to_h : {}
      result
    end
    def bot_difficulty(options,participant)
      values=normalize_bot_options(options)
      values['bot_difficulties'].fetch(participant.to_s.downcase,values['difficulty'])
    end
    def with_bot_difficulty(options,participant,level,players:)
      raise ArgumentError,'invalid computer difficulty' unless %w[easy normal hard].include?(level)
      values=normalize_options(options)
      ids=players.map(&:downcase)
      levels=values['bot_difficulties'].select { |who,_| ids.include?(who) }
      levels[participant.downcase]=level if ids.include?(participant.downcase)
      values.merge('bot_difficulties'=>levels)
    end
    def notification_variant(options)
      notification_option_keys(options).filter_map { |key| notification_choice(options,key) }.join(', ')
    end
    def options_error(options, player_count: nil)
      return if !player_count || options['mode']=='campaign'
      require_relative '../lib/power_empires/map_index'
      range=GameRoomPowerEmpires::OriginalLayouts::SEATS[options['map']]
      return _('Choose a battle map.') unless range
      lo,hi=range
      limit=[hi,maximum_players].min
      return _('This map is for %{min} to %{max} players.') % {min:lo,max:limit} unless player_count.between?(lo,limit)
      if options['team_size']==2 && (player_count<4 || player_count.odd?)
        _('Teams of two need an even number of players and at least two teams.')
      end
    end
    def build_table_preparation(program)
      require_relative '../lib/power_empires/table_preparation'
      GameRoomPowerEmpires::TablePreparation.new(program,self)
    end
    def build_client(program, **services)
      require_relative '../lib/power_empires/client'
      GameRoomPowerEmpires::Client.new(program,self,**services.slice(:clock, :channel_factory))
    end
    def participant_replacement_error(replay, **)
      _('Players keep their armies until the battle ends.') if replay && !replay.finished?
    end
    def surface_spec(_replay, _viewer)
      GameSurfaces::BattleMapSpec.new(header: _('Battle map'))
    end

    # Only generations, transfer receipts and a final result are public.
    def replay(session, events, repository)
      players = repository.players_for(session)
      opts = options_from_json(session['options'])
      initial = (session['__insertion_user'] || session['player_one'] || players.first).to_s
      state = {options: opts, owner: session['__table_owner'] || initial, boot: nil, referee: nil}
      teams = team_assignment(opts,players: players)
      units = teams ? teams.team_ids : players
      history, accepted, winner, draw = [starting_history(players)], [], nil, false
      GameRoomActionPayload.each(events, RESULT_DATA_ACTION, ResultEventReader.new(repository), session, controls:true) do |data, _actor, batch|
        event=batch.last
        author = event['__insertion_user'] || repository.actor_of(event,session)
        next unless batch.all? do |part|
          who=part['__insertion_user'] || repository.actor_of(part,session)
          same_user?(who,author) && same_user?(who,part['__authority_user'] || initial)
        end
        next if data && data.keys!=['result']
        value = data ? data['result'] : event['value']
        case data ? END_ACTION : event['action']
        when BEGIN_ACTION
          next unless !state[:boot] && boot_token?(value)
          state[:boot], state[:generation], state[:referee] = value, value, author
        when HANDOFF_ACTION
          next unless receipt?(value,state[:generation]) && !same_user?(author,state[:referee])
          state[:generation],state[:receipt],state[:referee]=value[16,16],value[32,32],author
        when END_ACTION
          next unless state[:boot] && (decoded=result_values(value,units.length,players.size))
          value,scores,capitulations,losses=decoded
          next unless value=='interrupted' || same_user?(author,state[:referee])
          if value == 'interrupted'
            state[:interrupted] = true
            accepted.concat(batch)
            break # The normal room interruption closes this game, not a draw or a ranked result.
          end
          state[:scores]=scores if scores
          state[:economic_defeats]=losses if losses
          state[:capitulations]=capitulations if capitulations
          draw = value == 'draw'
          winner = units.fetch(value.to_i) unless draw
          entry = result_history(event_id: repository.event_id(event),winner: winner,draw: draw)
          if winner && teams
            names=teams.members_for(winner).map { |p| participant_name(p) }
            entry.text = names.one? ? (_('%{player} won the game.') % {player:names.first}) :
              (_('Game winners: %{players}.') % {players:names.join(', ')})
          end
          if winner && capitulations && !capitulations.empty?
            reason=capitulations.map { |i| _('%{player} capitulated.') % {player:participant_name(players.fetch(i))} }.join(' ')
            entry.text += ' '+(_('Reason for victory: %{reason}') % {reason:reason})
          end
          history << entry
          accepted.concat(batch)
          break
        else
          next
        end
        accepted.concat(batch)
      end
      Replay.new(board: nil, players: players, current_player: nil, winner: winner, draw: draw,
        accepted_events: accepted, history: history, state: state)
    end
    def result_text(replay); replay.finished? ? replay.history.last.text : nil; end
    def interruption_reason(replay); 'power_empires_authority_lost' if replay.state[:interrupted]; end
    def automatic_actor(_replay,viewer,table_owner:); viewer; end
    def automatic_action(replay, actor, context: nil)
      return unless context && !replay.finished? && !replay.state[:interrupted] &&
        (same_user?(actor,context.table_owner) || same_user?(actor,replay.players.first)) &&
        same_user?(context.table_owner,replay.state[:owner])
      data = context.local_data || {}
      if !replay.state[:boot]
        token = data['power_empires_boot']
        return {'kind'=>'command','action'=>BEGIN_ACTION,'value'=>token} if boot_token?(token)
      else
        if !same_user?(context.table_owner,replay.state[:referee])
          receipt=data[HANDOFF_ACTION]
          return {'kind'=>'command','action'=>HANDOFF_ACTION,'value'=>receipt} if receipt?(receipt,replay.state[:generation])
          return unless data[END_ACTION]=='interrupted'
        end
        value = data[END_ACTION]
        teams = team_assignment(replay.state[:options],players: replay.players)
        return {'kind'=>'command','action'=>END_ACTION,'value'=>value} if result_values(value,teams ? teams.team_ids.size : replay.players.size,replay.players.size)
      end
      nil
    end
    def automatic_action_due?(replay, actor, context: nil); !automatic_action(replay,actor,context:context).nil?; end
    def moderator_action?(selection); [BEGIN_ACTION,HANDOFF_ACTION,END_ACTION].include?(selection['action']); end
    def action_for(selection, replay, actor, context: nil)
      return [:finished,nil] if replay.finished?
      wanted = automatic_action(replay,actor,context: context)
      return [:invalid,nil] unless wanted && %w[kind action value].all? { |k| selection[k]==wanted[k] }
      plan=if wanted['action']==END_ACTION && wanted['value'].length>GameRoomEventProtocol::MAX_VALUE_LENGTH
        ActionPlan.new(events:GameRoomActionPayload.commands(RESULT_DATA_ACTION,{'result'=>wanted['value']}))
      else
        event_plan(wanted['action'],wanted['value'])
      end
      [:ok,plan]
    end

    private
    def receipt?(text,generation)
      generation && text.is_a?(String) && /\A[0-9a-f]{64}\z/.match?(text) &&
        text.start_with?(generation) && text[16,16]!=generation
    end
    def result_values(value,sides,count)
      return [value,nil] if valid_result?(value,sides)
      return unless value.is_a?(String) && value.start_with?('[') && value.bytesize<=4096
      data=JSON.parse(value,max_nesting:4)
      return unless data.is_a?(Array) && [2,3,4].include?(data.size)
      side,rows,capitulations,losses=data
      if data.size==4
        return unless losses.is_a?(Array) && losses.size<=count && losses.uniq==losses &&
          losses.all? { |n| n.is_a?(Integer) && n.between?(0,count-1) }
      end
      if data.size>=3
        return unless capitulations.is_a?(Array) && capitulations.size<=count && capitulations.uniq==capitulations &&
          capitulations.all? { |n| n.is_a?(Integer) && n.between?(0,count-1) }
      end
      return unless side!='interrupted' && valid_result?(side,sides) && rows.is_a?(Array) && rows.size==count &&
        rows.all? { |r| r.is_a?(Array) && r.size==8 && r.all? { |n| n.is_a?(Integer) && n.between?(0,2**53-1) } }
      return if losses && !(losses & capitulations).empty?
      [side,rows,capitulations,losses]
    rescue JSON::ParserError
      nil
    end
    def valid_result?(value,sides)
      %w[draw interrupted].include?(value) ||
        (value.is_a?(String) && /\A(?:[0-9]|1[0-5])\z/.match?(value) && value.to_i<sides)
    end
    def boot_token?(value); value.is_a?(String) && /\A[0-9a-f]{16}\z/.match?(value); end
    def choice(key,label,pairs,visible_if=nil,default:pairs.first.first)
      OptionDefinition.new(key:key,label:label,kind: :choice,default:default,visible_if:visible_if,
        choices:pairs.map { |v,l| OptionChoice.new(value:v,label:l) })
    end
  end
end
require_relative 'generated/rulebooks/power_empires'
