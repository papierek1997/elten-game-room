require_relative '../../support/ui'

class Program
  def self.server_app(**options); @server_app_uuid = options.fetch(:uuid); end
  def self.server_app_uuid; @server_app_uuid; end
  def self.app_runtime; nil; end
end

require_relative '../../../__app'
require_relative '../../../lib/deathmatch/client'

def assert(value, message)
  raise message unless value
end

game = GameRoomGames::Deathmatch.new
assert(game.personal_settings_label == 'Deathmatch settings', 'Deathmatch has no personal settings entry')
assert(game.personal_settings_action == :show_deathmatch_settings, 'Deathmatch settings action is missing')
assert(EltenGameRoom.private_method_defined?(:show_deathmatch_settings), 'Waiting-room settings entry point is missing')
assert(GameRoomDeathmatch::Client.method_defined?(:show_settings), 'Running-match settings entry point is missing')
puts 'PASS Deathmatch personal settings entry points'
