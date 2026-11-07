require_relative '../native_live_sessions'

class DeathmatchTournamentProgram < ProgramDouble
  def self.deathmatch_progression_app; '11111111-1111-1111-1111-111111111111'; end

  def server_table(name, uuid)
    raise 'Wrong XP probe' unless name == 'deathmatch_xp' && uuid == self.class.deathmatch_progression_app
    Object.new.tap do |table|
      table.define_singleton_method(:select) do |where:, limit:|
        unless where.keys == ['account'] && !where['account'].to_s.empty? && limit == 1
          raise 'Unbounded Deathmatch XP probe'
        end
        []
      end
    end
  end
end
