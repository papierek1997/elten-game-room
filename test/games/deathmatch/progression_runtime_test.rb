require_relative '../../support/host_source'
require EltenTestHost.file('src/eapi/resources.rb')
require_relative '../../../lib/deathmatch/progression_runtime'

module Session
  def self.name; 'alice'; end
end

class DeathmatchProgressionRuntimeProgram
  extend GameRoomDeathmatch::ProgressionRuntime
  def self.app_runtime; @runtime; end
  def self.runtime=(value); @runtime = value; end
  def self.server_app_uuid; 'production'; end
end

program = DeathmatchProgressionRuntimeProgram
runtime = Object.new
managed = []
runtime.define_singleton_method(:manage) { |resource| managed << resource }
runtime.define_singleton_method(:release) { |resource| managed.delete(resource) }
program.runtime = runtime
program.deathmatch_progression_app = '11111111-1111-1111-1111-111111111111'
begin
  program.deathmatch_progression_tick
  raise 'Background tick opened real XP without an ordinary match' unless managed.empty?
  service = program.deathmatch_progression
  raise 'Native class-owned runtime was not passed to the worker' unless service && managed.length == 1
  raise 'Repeated reads replaced the service' unless program.deathmatch_progression.equal?(service)
  program.stop_deathmatch_progression
  raise 'Stopping XP left its managed worker' unless managed.empty?
  raise 'Restart did not create a fresh service' if program.deathmatch_progression.equal?(service)
  puts 'PASS native class-runtime contract: service initialization, reuse, stop and restart'
ensure
  program.stop_deathmatch_progression
end
