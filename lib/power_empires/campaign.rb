# frozen_string_literal: true
require_relative 'scenarios'
require_relative 'commander'
require_relative 'mission_journal'
require_relative '../game_room_localization'

module GameRoomPowerEmpires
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
      stage(1,-> { _('The frontier settlement') },-> { _('To complete this mission, build a second farm and a barracks. You already have one farm.') }),
      stage(2,-> { _('Hold the frontier') },-> { _('Defend the settlement and defeat the attacking force.') }),
      stage(3,-> { _('Through the undead') },-> { _('Take a unit to C1. Your priests know exorcism.') }),
      stage(4,-> { _('The fallen riders') },-> { _('Reach D1. At B1 your priests can bring fallen riders back to life.') }),
      stage(5,-> { _('Crossing the ocean') },-> { _('Reach F1. Your priest can convert enemy transports.') }),
      stage(6,-> { _('The dark archers') },-> { _('Defeat the dark archers. You command priests and cavalry.') }),
      stage(7,-> { _('The lone archer') },-> { _('Defeat the enemy riders. Select your archer to improve it.') }),
      stage(8,-> { _('An army from the fallen') },-> { _('Defeat the enemy. Your necromancer can raise the dead. Reinforced arrows and Incendiary arrows are already researched.') }),
      stage(9,-> { _('Deadly fog') },-> { _('Defeat all enemy troops and destroy the towers at D1. Enemy archers start at B1 and riders at C1.') }),
      stage(10,-> { _('Across the gap') },-> { _('Defeat the cannon towers at C1. Your mage can recall troops.') }),
      stage(11,-> { _('Escort the catapults') },-> { _('Defeat the enemy riders and destroy the cannon towers at J1. Protect your catapults on the way.') }),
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
        case stage
        when STAGES.first
          _('An army has crossed the frontier, destroying settlements in its path. Establish a base near the border. Enemy scouts have been seen nearby.')
        when STAGES[3]
          _('Your riders at B1 fall at the start of this mission. Lead your priests from A1 to B1 and use Resurrection to bring them back. Each cast restores up to six riders. Reach D1 with at least one unit; defeating every enemy is not required.')
        when STAGES[5]
          _('The dark archers are invisible. Your priests start at A1 and your riders at B1. Select a priest and use Reveal this sector on B1, then on C1, so your riders can attack the revealed enemies. The spell lasts ten seconds of game time; cast it again when needed. Defeat all enemies to complete the mission.')
        when STAGES[8]
          [
            _('You command six necromancers at A1. Use Deadly fog to weaken the enemy troops. It also harms your living units, but does not damage buildings.'),
            _('After the fighting, move close to the fallen and use Raise the dead to create troops for the assault on the towers. The summoned skeleton archers benefit from Reinforced arrows and Incendiary arrows, which are already researched.'),
            _('With your necromancers selected, choose a spell with A or Shift+A. For Deadly fog, point to the enemy sector and press Enter; for Raise the dead, press Enter near the bodies. Use V to read your mana and F9 to repeat the objective.')
          ].join("\n\n")
        when STAGES[9]
          _('Your mage starts at B1 and 130 infantry wait at A1. Recall brings existing troops to the mage for 150 mana. Its capacity depends on distance: 36 housing points from an adjacent sector, falling to 12 at five sectors or farther. Recall the infantry in batches and gather a force before attacking the three cannon towers at C1. You do not need to transfer every soldier to win.')
        when STAGES[10]
          _('You start at A1 with ten riders and ten catapults. Enemy riders can attack your column from C3. Your riders move much faster than the catapults: a shared move order does not keep them together. You can clear C3 first, then advance with the riders protecting the catapults. Use the catapults against the cannon towers at J1; keep enemy riders away from them, because they cannot fire at very close targets.')
        end
      end
      def briefing
        [goal,opening].compact.join("\n\n")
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
