# frozen_string_literal: true
require_relative 'scenarios'
require_relative 'commander'
require_relative 'mission_journal'
require_relative '../game_room_localization'

module GameRoomRTS
  # Goals, opening forces, scripted orders and victory are read from one
  # source. The text below is a short player briefing, not a second set of
  # (potentially different) hard-coded victory conditions.
  module Campaign
    using GameRoomLocalization::Translations
    Stage=Struct.new(:layout,:title,:briefing,keyword_init:true) do
      def name; title.call; end
      def goal; briefing.call; end
    end
    def self.stage(n,title,goal)
      Stage.new(layout:n.is_a?(Integer) ? "campaign/#{n}" : n,title:title,briefing:goal).freeze
    end
    STAGES=[
      stage(1,-> { _('The frontier settlement') },-> { _('You already have one farm. Build a second farm and a barracks.') }),
      stage(2,-> { _('Hold the frontier') },-> { _('Defend the settlement and defeat the attacking force.') }),
      stage(3,-> { _('Through the undead') },-> { _('Take a unit to C1. Your priests know exorcism.') }),
      stage(4,-> { _('The fallen riders') },-> { _('Reach D1. At B1 your priests can bring fallen riders back to life.') }),
      stage(5,-> { _('Crossing the ocean') },-> { _('Reach F1. Your priest can convert enemy transports.') }),
      stage(6,-> { _('The dark archers') },-> { _('Defeat the dark archers. You command priests and cavalry.') }),
      stage(7,-> { _('The lone archer') },-> { _('Defeat the enemy riders. Select your archer to improve it.') }),
      stage(8,-> { _('An army from the fallen') },-> { _('Defeat the enemy. Your necromancer can raise the dead. Reinforced arrows and Incendiary arrows are already researched.') }),
      stage(9,-> { _('Deadly fog') },-> { _('Defeat the army and towers. Your necromancers know deadly fog. Reinforced arrows and Incendiary arrows are already researched.') }),
      stage(10,-> { _('Across the gap') },-> { _('Defeat the cannon towers at C1. Your mage can recall troops.') }),
      stage(11,-> { _('Escort the catapults') },-> { _('Escort the catapults towards I1 and eliminate the opposing force.') }),
      stage(12,-> { _('A path through the forest') },-> { _('Reach B1. Felling trees can open the way.') })
    ].freeze
    OUTPOST=stage('orc/0',-> { _('The orc outpost') },-> { _('Build up your settlement and defeat the orcs.') })
    module_function
    def open(index,seed:1)
      raise ArgumentError,'unknown mission' unless index==:outpost || index.is_a?(Integer) && index.between?(0,STAGES.size-1)
      Mission.new(index==:outpost ? OUTPOST : STAGES.fetch(index),seed)
    end
    class Mission
      using GameRoomLocalization::Translations
      attr_reader :world,:stage,:journal
      def initialize(stage,seed)
        @stage=stage
        @world=World.new(**Scenarios.original(stage.layout,1,seed:seed,mission:true))
        @journal=MissionJournal.new(@world,stage.layout,seed)
      end
      def opening
        _('An army has crossed the frontier, destroying settlements in its path. Establish a base near the border. Enemy scouts have been seen nearby.') if stage==STAGES.first
      end
      def goal
        if stage==STAGES.first && world.goals(0).one?
          return _('Build a second farm.') if world.goals(0).first==[101,151,83]
          return _('Build a barracks.') if world.goals(0).first==[101,151,99]
        end
        stage.goal
      end
      def victory_text
        return _('The frontier settlement is ready. Mission complete.') if world.take_narration.include?([7502])
        _('Mission complete.')
      end
      def step; world.step; end
    end
  end
end
