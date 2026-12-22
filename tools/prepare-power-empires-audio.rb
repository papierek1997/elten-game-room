# frozen_string_literal: true
# Local authoring tool, never a runtime downloader. The upstream BSD grant
# covers Python only. See LICENSES/SOUNDRTS-AUDIO.txt for the separate
# confirmation covering recordings in Power Games.
require 'digest'
require 'fileutils'
require 'json'
require_relative 'encode_audio'
require_relative '../lib/power_empires/cues'

module PowerEmpiresAudioImport
  REVISION = 'f3bd98384fb991e17b55e2f40bf31bf9e1f14989'
  PRIVATE_ROOT = File.expand_path('../tmp/power-empires-audio', __dir__)
  # For the soundpack at REVISION, join two phase-matched portions of
  # the sustained high note at 48 kHz. Keep the attack and the original
  # release, with a 48 ms crossfade and a short fade on the room tail.
  ATTACK_ALERT_FILTER = [
    'aresample=48000,asplit=2[head][release]',
    '[head]atrim=end_sample=71184[a]',
    '[release]atrim=start_sample=142617:end_sample=167817,asetpts=PTS-STARTPTS,afade=t=out:ss=10080:ns=15120:curve=hsin[b]',
    '[a][b]acrossfade=ns=2304:c1=hsin:c2=hsin'
  ].join(';').freeze
  module_function

  def sources(root)
    mod = File.join(root, 'mods', 'soundpack', 'ui', 'effects')
    base = File.join(root, 'res', 'ui', 'effects')
    ids = Dir.children(mod).sort
    expected = GameRoomPowerEmpires::Cues::MOD_IDS.map { |id| "#{id}.ogg" }.sort
    raise 'Soundpack inventory changed; review the effect mapping before importing' unless ids == expected
    (GameRoomPowerEmpires::Cues::ALL_IDS - GameRoomPowerEmpires::Cues::EXTRA_IDS).to_h do |id|
      if (actor=GameRoomPowerEmpires::Cues::ACTOR_SOURCE[id])
        lang,original=actor
        path=File.join(root,'res',lang=='en' ? 'ui' : "ui-#{lang}",'actor',"#{original}.ogg")
        raise "Missing original actor: #{path}" unless File.file?(path)
        next [id,[path,"actor-#{lang}"]]
      end
      from_mod = GameRoomPowerEmpires::Cues::MOD_IDS.include?(id)
      path = File.join(from_mod ? mod : base, "#{id}.ogg")
      raise "Missing required #{from_mod ? 'soundpack' : 'base'} effect #{id}" unless File.file?(path)
      [id, [path, from_mod ? 'soundpack' : 'base']]
    end
  end

  def prepare(root)
    head, status = Open3.capture2('git', '-C', root, 'rev-parse', 'HEAD')
    raise 'Unexpected SoundRTS revision' unless status.success? && head.strip == REVISION
    changes, status = Open3.capture2('git', '-C', root, 'status', '--porcelain', '--',
      'mods/soundpack/ui/effects', 'res/ui/effects','res/ui/actor','res/ui-cs/actor','res/ui-es/actor','res/ui-ru/actor')
    raise 'Source effects have local changes' unless status.success? && changes.empty?
    inventory = sources(root)
    FileUtils.mkdir_p(PRIVATE_ROOT)
    # Use a fresh bank. A failed conversion or a changed upstream cannot
    # silently overwrite the last complete one or create a valid manifest.
    out = Dir.mktmpdir('bank-', PRIVATE_ROOT)
    bank = inventory.map do |id, (source, origin)|
      filename = "#{GameRoomPowerEmpires::Cues.name(id)}.opus"
      target = File.join(out, filename)
      filter = id == 1078 ? ATTACK_ALERT_FILTER : nil
      stream = GameRoomAudioEncoding.encode(source, target, audio_filter: filter)
      { id: id, from: origin, source_sha256: Digest::SHA256.file(source).hexdigest,
        file: filename, sha256: Digest::SHA256.file(target).hexdigest, channels: stream.fetch('channels') }
    end
    File.write(File.join(out, 'bank.json'), JSON.pretty_generate({
      revision: REVISION, distribution_notice: 'LICENSES/SOUNDRTS-AUDIO.txt', effects: bank
    }))
    puts "#{out}: #{bank.length} effects (#{inventory.values.count { |_, origin| origin == 'soundpack' }} from soundpack)"
  end
end

if $PROGRAM_NAME == __FILE__
  abort 'Usage: ruby tools/prepare-power-empires-audio.rb SOUNDRTS_CHECKOUT' unless ARGV.length == 1
  PowerEmpiresAudioImport.prepare(File.realpath(ARGV.first))
end
