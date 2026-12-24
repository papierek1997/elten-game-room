# frozen_string_literal: true
module GameRoomPowerEmpires
  module ParticipantField
    using GameRoomLocalization::Translations
    OBSERVER_MAP_KEYS=%i[inspect next_object previous_object examine escape_map zoom battle_clock battle_menu
      hush_history louder quieter older_alert newer_alert previous_channel next_channel objective clear resign end_battle
      useful_target previous_useful toggle_bell toggle_tick next_scouted prev_scouted next_resources prev_resources
      next_enemy prev_enemy next_unexplored prev_unexplored].freeze
    OBSERVER_ARMY_KEYS=%i[worker_one worker_prev idle idle_prev all_idle local_idle all_workers all_troops all_mobile
      idle_building any_one any_prev local_one local_prev local_workers local_troops local_all ungroup unit_status health
      follow locate directory one_unit buildings previous_building worker all_buildings forces previous_forces selection
      command_object local_vehicles global_vehicles local_idle_catapults all_idle_catapults].freeze
    def eliminated?; @seat.respond_to?(:eliminated?) && @seat.eliminated?; end
    def participant_fates; @seat.respond_to?(:participant_fates) ? @seat.participant_fates : []; end
    def economic_defeat?; @seat.summary&.[](:no_recovery)==true; end
    def defeat_text
      return _('Surrendered.') if @seat.respond_to?(:number) && @seat.number && participant_fates[@seat.number]==:surrender
      if @seat.respond_to?(:observation_allies) && @seat.observation_allies.any?
        _('All your units have been defeated. You lose this match. You can still explore the map and follow a surviving ally.')
      else
        _('You lost this battle. You can still explore the map.')
      end
    end
    def sync_observation
      return unless eliminated?
      target=@seat.observation_target if @seat.respond_to?(:observation_target)
      state=[:observing,target]
      return if @observation_state==state
      @observation_state=state
      clear_failed_selection
      stop_follow
      @chosen_order=@pending_menu=@pending_selection=nil
    end
    private
    def observing_name
      target=@seat.observation_target if @seat.respond_to?(:observation_target)
      @participant_name&.call(target) if target
    end
    def observation_key?(key)
      return true if OBSERVER_MAP_KEYS.include?(key)
      permitted=OBSERVER_ARMY_KEYS.include?(key) || key.to_s.match?(/\A(one|prev|local|global)_type[0-6]\z/)
      return true if permitted && observing_name
      @say.call(_('You are observing. Only an ally\'s army can be inspected with army shortcuts.'))
      false
    end
    def choose_observed_ally
      choices=@seat.observation_allies
      return @say.call(_('You are observing. Only map objects are available without a living ally.')) if choices.empty?
      choice=@choose.call(_('Observer perspective'),choices.map { |s| @participant_name.call(s) })
      return unless choice.is_a?(Integer) && choice.between?(0,choices.size-1)
      return unless @seat.set_observation_target(choices[choice])
      sync_observation
      @say.call(_('Observing: %{player}.') % {player:observing_name})
    end
  end
end
