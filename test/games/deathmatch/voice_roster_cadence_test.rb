require_relative '../../support/deathmatch_client'

class DeathmatchClientTest::Audio
  attr_accessor :character_voices
end

def voice_packets(channel)
  channel.sent.count { |data| JSON.parse(data).dig('d', 'action') == 'voices' }
end

h = DeathmatchClientTest::Harness.new
begin
  h.advance(30)
  host, guest = h.clients.values_at('Alice', 'Bob')
  channel = h.channels.fetch('Alice')
  before = voice_packets(channel)
  before_states = channel.sent.count { |data| JSON.parse(data).dig('d', 'action') == 'snapshot' }
  h.advance(250)
  count = voice_packets(channel) - before
  states = channel.sent.count { |data| JSON.parse(data).dig('d', 'action') == 'snapshot' } - before_states
  assert(count.between?(9, 11), "Unchanged voices sent #{count} packets in 10 seconds instead of about 10")
  assert(states >= 100, 'Cosmetic throttling slowed gameplay snapshots')

  program = h.programs.fetch('Alice')
  program.define_singleton_method(:deathmatch_preferences) { {'character_voices' => {'soldier' => 'radio4'}} }
  host.send(:refresh_preferences)
  h.advance(3)
  assert(h.audios.fetch('Bob').character_voices.first == 'radio4', 'Changed voice waited for the heartbeat')

  channel.drop = true
  guest.send(:clear_voice_roster, reset_sequence: true)
  h.advance(28)
  assert(h.audios.fetch('Bob').character_voices.nil?, 'Dropped packet fixture unexpectedly delivered voices')
  channel.drop = false
  h.advance(28)
  assert(h.audios.fetch('Bob').character_voices.first == 'radio4', 'Lost cosmetic state did not recover on the next heartbeat')
  puts "PASS unchanged voices: #{count} packets / 10 seconds; #{states} gameplay snapshots unchanged; immediate preference change and dropped-packet recovery"
ensure
  h.close
end
