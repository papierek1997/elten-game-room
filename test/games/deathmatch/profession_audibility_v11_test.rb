require_relative '../../support/deathmatch_audio'
require_relative '../../../lib/deathmatch/audio'

module ProfessionAudibilityTest
  def self.level(kind, distance, professions: nil, own: false, rear: false)
    engine = GameRoomDeathmatch::Engine.new(player_count: 2)
    engine.configure_professions(professions) if professions
    state = engine.snapshot
    state['p'][0][0], state['p'][0][1], state['p'][0][2] = 0, 0, 0
    state['p'][1][0], state['p'][1][1] = 0, rear ? -distance : distance
    state['fx'] = [[1, kind, own ? 0 : 1, 0, rear ? -distance : distance, nil]]
    program = RadarProgramProbe.new
    audio = GameRoomDeathmatch::Audio.new(program)
    audio.load
    audio.update(state, viewer: 0, paused: false, radar_paused: true)
    sounds = program.sounds.reject { |id, _, _| id == 'deathmatch_radar' }
    raise "No effect voice for #{kind}" unless sounds.length == 1
    sound = sounds.first.last
    [sound.volume, sound.plays]
  ensure
    audio&.close
  end

  if ARGV.empty? || ARGV.include?('shots')
    [nil, %w[soldier soldier], %w[soldier partisan]].each do |professions|
      %w[shot shot_7 shot_14].each do |kind|
        [0, 69, 70, 100, 140, 200].each do |distance|
          [false, true].each do |rear|
            level, plays = level(kind, distance, professions: professions, rear: rear)
            expected = 1.0 / (1.0 + distance * 0.12)
            expected *= 0.7 if rear && distance > 0
            raise "Ordinary #{kind} changed at #{distance}: #{level} != #{expected}" unless (level - expected).abs < 1e-12 && plays == 1
          end
        end
      end
    end
    [30, 100, 200].each do |distance|
      ordinary = level('shot', distance).first
      sniper = level('shot_15', distance, professions: %w[soldier partisan]).first
      raise 'Sniper does not carry farther' unless sniper > ordinary
      raise 'Sniper doubled reach is inconsistent' unless (sniper - level('shot', distance / 2.0).first).abs < 1e-12
    end
    raise 'Own shot gain changed' unless level('shot', 0, own: true).first == 0.65 && level('shot_15', 0, own: true).first == 0.65
    puts 'PASS ordinary shot attenuation matches 152ecdc at 0..200 fields, front/rear/own; sniper has double attenuation distance'
  end
  if ARGV.empty? || ARGV.include?('steps')
    %w[step land].each do |kind|
      [0, 28, 29, 30].each do |distance|
        legacy = level(kind, distance)
        soldier = level(kind, distance, professions: %w[soldier soldier])
        raise "Legacy #{kind} differs from Soldier at #{distance}: #{legacy} != #{soldier}" unless legacy == soldier
        raise "Legacy #{kind} fade differs at #{distance}" unless (legacy.first - [1.0 - distance / 30.0, 0.0].max).abs < 1e-12
      end
    end
    puts 'PASS legacy Soldier footsteps/landing fade at 30 fields with unchanged close loudness'
    {'soldier' => 30.0, 'berserker' => 30.0, 'partisan' => 21.0, 'mercenary' => 40.0}.each do |profession, range|
      %w[step land].each do |kind|
        [0, 5, 10, range - 1, range].each do |distance|
          volume = level(kind, distance, professions: ['soldier', profession]).first
          raise "#{profession} #{kind} is not fading" unless (volume - [1.0 - distance.floor / range, 0.0].max).abs < 1e-12
        end
      end
    end
    puts 'PASS all professions use gradual floating-point footstep/landing attenuation'
  end
end
