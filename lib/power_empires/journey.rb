# frozen_string_literal: true
require_relative 'campaign'
require_relative 'storage'

module GameRoomPowerEmpires
  # Campaign chapter selection belongs to this login on this installation,
  # not to the table or to another login that happens to use the computer.
  # Only a victory from the currently open mission can unlock the next one.
  # Never write from a simulation tick or replace the other logins' progress.
  class Journey
    FILE='power-empires-campaign.json'
    attr_reader :mission,:chapter
    SLOTS='power-empires-saved-missions.json'
    def initialize(storage,account)
      raise ArgumentError,'missing campaign login' unless account.is_a?(String) && !account.strip.empty?
      @storage,@login=storage,account.downcase
      @completed,@extra=read_entry(Storage.read(storage,FILE))
    end

    def choices
      (0..[@completed,Campaign::STAGES.size-1].min).to_a + [:outpost]
    end
    def recommended; [@completed,Campaign::STAGES.size-1].min; end
    def completed?(id); id==:outpost ? @extra : id.is_a?(Integer) && id>=0 && id<@completed; end
    def checkpoint(id)
      slots=Storage.read(@storage,SLOTS).fetch(@login,{})
      raise IOError,'invalid saved missions' unless slots.is_a?(Hash)
      slots[id.to_s]
    end
    def save_mission
      return false unless @mission && !@mission.world.outcome
      set_checkpoint(@chapter,@mission.journal.snapshot)
      true
    rescue IOError,SystemCallError,MissionJournal::Invalid
      false
    end
    def set_checkpoint(id,value)
      Storage.update(@storage,SLOTS) do |doc|
        slots=doc.fetch(@login) { doc[@login]={} }
        raise IOError,'invalid saved missions' unless slots.is_a?(Hash)
        value ? slots[id.to_s]=value : slots.delete(id.to_s)
      end
    end
    def start(id,seed:1,snapshot:nil)
      raise ArgumentError,'locked or unknown mission' unless choices.include?(id)
      raise ArgumentError,'campaign already running' if @mission
      raise MissionJournal::Invalid if snapshot && !(snapshot.is_a?(Hash) && snapshot['seed'].is_a?(Integer) && snapshot['seed'].between?(0,2**31-1))
      story=Campaign.open(id,seed:snapshot ? snapshot.fetch('seed') : seed)
      story.journal.load(snapshot) if snapshot
      @mission=story
      @chapter=id
      @mission
    end
    def leave(mission)
      return :inactive unless @mission && @mission.equal?(mission)
      side=@mission.world.outcome unless @mission.journal.loading?
      id=@chapter
      @mission=@chapter=nil
      return :abandoned if side.nil?
      return :defeat unless side==0
      if id==:outpost
        @dirty=true unless @extra
        @extra=true
      elsif id==@completed
        @completed+=1
        @dirty=true
      end
      return :unsaved_victory unless save
      # Only a durable victory supersedes a player's manual checkpoint.
      begin
        set_checkpoint(id,nil) if checkpoint(id)
      rescue IOError,SystemCallError
        # Keeping an older save does not undo the win.
      end
      :victory
    end

    def save
      return true unless @dirty
      root=Storage.update(@storage,FILE) do |doc|
        old,extra=read_entry(doc)
        doc[@login]={'chapters'=>[old,@completed].max,'outpost'=>extra || @extra}
      end
      done,extra=read_entry(root)
      raise IOError,'campaign progress not saved' if done<@completed || (@extra && !extra)
      @completed,@extra,@dirty=done,extra,false
      true
    rescue IOError,SystemCallError
      false # retain progress for this visit and allow another save
    end

    private
    def read_entry(doc)
      raise IOError,'invalid campaign progress' unless doc.is_a?(Hash)
      return [0,false] unless doc.key?(@login)
      record=doc.fetch(@login)
      raise IOError,'invalid campaign entry' unless record.is_a?(Hash) && record['chapters'].is_a?(Integer) &&
        record['chapters'].between?(0,Campaign::STAGES.size) && [true,false].include?(record['outpost'])
      [record['chapters'],record['outpost']]
    end
  end
end
