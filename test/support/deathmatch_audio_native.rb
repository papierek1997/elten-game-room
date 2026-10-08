require 'fiddle'

module Log
  def self.method_missing(level, *args)
    $stderr.puts("#{level}: #{args.join(' ')}") unless level == :debug
  end
  def self.respond_to_missing?(*) = true
end

module Configuration
  def self.usefx = false
  def self.method_missing(*) = nil
  def self.respond_to_missing?(*) = true
end

module EltenPath
  def self.normalize(path) = path.to_s.tr('\\', '/')
  def self.join(*parts) = File.join(*parts.flatten.compact.map { |part| normalize(part) })
end

host = ENV.fetch('ELTEN_HOST_SOURCE')
ENV.fetch('ELTEN_ROOT')
$LOAD_PATH.unshift(File.join(host, 'src'))
%w[ri/nativestructs platforms/windows/ri/win32structs platforms/windows/ri/systemhelpers ri/runtimepaths
   eapi/audio/bass eapi/audio/format eapi/audio/source eapi/audio/sound eapi/audio/soundpool
   eapi/audio/fx/audio3d].each { |file| load File.join(host, 'src', "#{file}.rb") }
Bass.instance_variable_set(:@setdeviceoninit, 0)
Bass.define_singleton_method(:prewarm_url_loader) { |*_args| nil }
Bass.init(0)

module DeathmatchAudioNative
  def self.decode(path)
    sound = Sound.new(stream: File.binread(path))
    raise "Cannot open #{path}" unless sound.opened?
    sound.effect_add(SoundEffect.new)
    rate, channels = sound.frequency.to_i, sound.channels.to_i
    data, buffer = ''.b, "\0".b * 3840 * channels
    loop do
      read = Bass::BASS_ChannelGetData.call(sound.source_channel, buffer, buffer.bytesize).to_i
      break if read <= 0
      data << buffer.byteslice(0, read)
    end
    raise 'Native decode returned no data' if data.empty?
    [data, rate, channels]
  ensure
    sound&.close
  end
end
