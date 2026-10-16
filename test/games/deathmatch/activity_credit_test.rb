require_relative '../../../lib/deathmatch/activity_credit'
require_relative '../../../lib/deathmatch/engine'
module DeathmatchActivityCreditTest
  extend self
  def assert(value, message); raise message unless value; end
  def minute(kind)
    credit = GameRoomDeathmatch::ActivityCredit.new
    players = [GameRoomDeathmatch::Player.new(0, 0, 0, 100)]
    result = []
    600.times do |frame|
      direction = kind == :varied && frame >= 300 ? -1 : 1
      players[0].x += 0.6 * direction unless kind == :idle
      players[0].angle += 1
      result |= credit.advance(0.1, players, {0 => {forward: direction}})
    end
    result
  end
  assert(minute(:idle).empty?, 'Turning alone earned activity XP')
  assert(minute(:held).empty?, 'One continuously held key earned activity XP')
  assert(minute(:varied) == [0], 'Sustained varied movement did not qualify')
  credit = GameRoomDeathmatch::ActivityCredit.new
  credit.combat(0, 1, 30)
  credit.replace_seat(1)
  assert(credit.advance(60, [], {}) == [0], 'Replacement inherited combat activity')
  assert(credit.advance(60, [], {}).empty?, 'One hit qualified later inactive minutes')
  puts 'PASS activity credit: turns, held key, varied movement, combat, replacement and minute reset'
end
