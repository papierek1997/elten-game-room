# frozen_string_literal: true
module GameRoomPowerEmpires
  # A defeated participant keeps their identity for commands, notices and
  # map visibility. Only explicitly allied read queries use the chosen army.
  module ParticipantObservation
    def enable_participant_observation; @participant_observation=true; end
    def eliminated?; summary[:eliminated]==true; end
    def participant_fates; @world.participant_fates; end
    def observation_allies; @world.observation_allies(@seat); end
    def observation_target
      choices=observation_allies
      @observation_target=choices.first unless choices.include?(@observation_target)
      @observation_target
    end
    def set_observation_target(target)
      return false unless observation_allies.include?(target)
      @observation_target=target
      true
    end
    def roster
      return super unless @participant_observation && eliminated?
      observation_target ? @world.roster(observation_target) : []
    end
    %i[unit_number distance_to_goal unit_mana owned_point factory fleet_status automation_flags].each do |method|
      define_method(method) do |id|
        return super(id) unless @participant_observation && eliminated?
        @world.public_send(method,observation_target,id) if observation_target
      end
    end
    def technologies
      return super unless @participant_observation && eliminated? && observation_target
      @world.technologies(observation_target)
    end
    def order(*)
      @participant_observation && eliminated? ? :unavailable : super
    end
  end
end
