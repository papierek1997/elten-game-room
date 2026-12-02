# Build-time only. Never distribute this tool or the source tree wholesale.
require "json"
require "fileutils"
require "pathname"
require "digest"
require "open3"

module GameRoomReleaseFiles
  ROOT_FILES = %w[__app.rb manifest.json README.md LICENSE THIRD_PARTY_NOTICES.md].freeze
  RUNTIME_DIRECTORIES = %w[games lib content Audio locale LICENSES].freeze
  README_TRANSLATIONS = %w[EN CS ES RU].map { |language| "content/readme/#{language}.md" }.freeze
  AUDIO_EXTENSIONS = %w[.ogg .opus .wav .wave .mp3 .flac .aac .m4a .wma .spx .webm].freeze
  REQUIRED_FILES = (ROOT_FILES + README_TRANSLATIONS + %w[locale/PL.mo LICENSES/RUBY.txt LICENSES/RUBY-BSDL.txt
    lib/vendor/unicode_normalize/normalize.rb lib/vendor/unicode_normalize/tables.rb]).freeze
  DEVELOPER_FILES = %w[developer/entry.rb developer/configuration.rb developer/settings.rb].freeze

  def self.allowed?(relative, developer_tools: false)
    return false if relative.split("/").any? { |part| part.start_with?(".") }
    (developer_tools && DEVELOPER_FILES.include?(relative)) || ROOT_FILES.include?(relative) || README_TRANSLATIONS.include?(relative) ||
      relative.match?(%r{\A(?:games|lib|content)/.+\.rb\z}) ||
      (relative.start_with?("Audio/") && AUDIO_EXTENSIONS.include?(File.extname(relative).downcase)) ||
      relative.match?(%r{\Alocale/[A-Za-z]{2}\.mo\z}) ||
      relative.match?(%r{\ALICENSES/.+\.txt\z}) ||
      relative.match?(%r{\Acontent/.+_(?:NOTICE|NOTICES|LICENSE|SOURCES)\.(?:md|txt)\z})
  end

  def self.files(source, developer_tools: false)
    source = File.realpath(source)
    selected = Dir.chdir(source) do
      entries = Dir.children(".")
      directories = entries.select do |path|
        RUNTIME_DIRECTORIES.include?(path) && File.directory?(path) && !File.symlink?(path)
      end
      candidates = entries.select { |path| ROOT_FILES.include?(path) } +
        directories.flat_map { |path| Dir.glob("#{path}/**/*", File::FNM_DOTMATCH) }
      candidates.concat(DEVELOPER_FILES) if developer_tools
      candidates.select { |path| File.file?(path) && allowed?(path, developer_tools: developer_tools) }.sort
    end
    # Identify missing root files before reporting a secondary require_relative failure.
    required = developer_tools ? REQUIRED_FILES + DEVELOPER_FILES : REQUIRED_FILES
    require_inventory!(selected, required)
    ruby = selected.grep(/\.rb\z/).to_h { |path| [path, true] }
    roots = ruby.key?('lib/tournaments/shared_hub.rb') ? ruby.keys.reject { |path| path.start_with?('lib/tournaments/') } : ruby.keys
    retained = roots.to_h { |path| [path, true] }
    until roots.empty?
      relative = roots.pop
      path = contained_file(source, relative)
      File.read(path, encoding: 'UTF-8').scan(/\brequire_relative\s*(?:\(\s*)?["']([^"']+)["']/) do |dependency,|
        dependency += '.rb' if File.extname(dependency).empty?
        resolved = Pathname.new(File.join(File.dirname(relative), dependency)).cleanpath.to_s.tr('\\', '/')
        raise "Release dependency is absent: #{relative} -> #{resolved}" unless ruby.key?(resolved)
        next if retained.key?(resolved)
        retained[resolved] = true
        roots << resolved
      end
    end
    selected.reject! { |path| ruby.key?(path) && !retained.key?(path) }
    require_inventory!(selected, required)
    folded = selected.map(&:downcase)
    raise "Case-insensitive release path collision" unless folded.uniq == folded
    sounds = Hash.new(0)
    selected.each do |relative|
      next if retained.key?(relative) # Already checked before dependency parsing.
      actual = contained_file(source, relative)
      if relative.start_with?("Audio/")
        header = File.binread(actual, 128)
        unless File.extname(relative) == ".opus" && header.start_with?("OggS") && header.include?("OpusHead")
          raise "Release audio must be Ogg Opus (.opus), authored at 144 kb/s VBR: #{relative}"
        end
        sounds[File.basename(relative, '.opus').downcase] += 1
      end
    end
    manifest = JSON.parse(File.read(File.join(source, "manifest.json")))
    manifest.fetch("required_assets", {}).fetch("sounds", []).each do |sound|
      raise "Required sound must have exactly one file: #{sound}" unless sounds[sound.downcase] == 1
    end
    selected.freeze
  end

  def self.require_inventory!(selected, required)
    missing = required - selected
    raise "Missing release files: #{missing.join(', ')}" unless missing.empty?
  end
  private_class_method :require_inventory!

  def self.contained_file(source, relative)
    actual = File.realpath(File.join(source, relative))
    raise "Release file escapes source: #{relative}" unless actual.start_with?(source + "/")
    actual
  end
  private_class_method :contained_file

  def self.stage(source, destination, workspace_staging: false, developer_tools: false)
    source = File.realpath(source)
    destination = File.expand_path(destination)
    raise "Release destination already exists" if File.exist?(destination)
    paths = files(source, developer_tools: developer_tools)
    # Resolve the existing parent, rejecting links back into the source tree.
    File.realpath(File.dirname(destination))
    if workspace_staging
      validate_workspace_destination(source, destination)
    else
      raise "Release destination must be outside the source tree" if within?(destination, source)
    end
    Dir.mkdir(destination)
    paths.each do |relative|
      target = File.join(destination, relative)
      FileUtils.mkdir_p(File.dirname(target))
      FileUtils.cp(File.join(source, relative), target, preserve: true)
    end
    raise "Staged release file list differs" unless files(destination, developer_tools: developer_tools) == paths
    paths.each do |relative|
      raise "Staged bytes differ: #{relative}" unless File.binread(File.join(source, relative)) == File.binread(File.join(destination, relative))
    end
    paths
  end

  def self.validate_workspace_destination(source, destination)
    workspace = File.join(source, "Workspace")
    expected = File::ALT_SEPARATOR == "\\" ? workspace.downcase : workspace
    parent = File.dirname(destination)
    parent = parent.downcase if File::ALT_SEPARATOR == "\\"
    unless parent == expected && canonical_target(workspace) == expected && File.dirname(canonical_target(destination)) == expected
      raise ArgumentError, 'Workspace staging requires a new direct subdirectory of <source>/Workspace'
    end
    return unless Pathname.new(source).ascend.any? { |directory| File.exist?(directory.join(".git")) }
    _output, status = Open3.capture2e("git", "-C", source, "check-ignore", "-q", "--", "Workspace/")
    raise 'Workspace must be ignored by Git before staging' unless status.success?
  end

  # The last components may not exist yet. Resolve their existing ancestor so
  # junctions/symlinks and Windows case aliases cannot bypass a boundary.
  def self.canonical_target(path)
    ancestor = File.expand_path(path)
    missing = []
    until File.exist?(ancestor) || File.symlink?(ancestor)
      missing.unshift(File.basename(ancestor))
      parent = File.dirname(ancestor)
      raise ArgumentError, "Missing path root: #{path}" if parent == ancestor
      ancestor = parent
    end
    resolved = File.join(File.realpath(ancestor), *missing)
    File::ALT_SEPARATOR == "\\" ? resolved.downcase : resolved
  end

  def self.within?(path, directory)
    target, root = canonical_target(path), canonical_target(directory)
    target == root || target.start_with?(root.delete_suffix('/') + '/')
  end

  def self.snapshot(source, developer_tools: false)
    rows = files(source, developer_tools: developer_tools).map do |relative|
      bytes = File.binread(File.join(source, relative))
      {path: relative, bytes: bytes.bytesize, sha256: Digest::SHA256.hexdigest(bytes)}
    end
    {schema: 1, files: rows, sha256: Digest::SHA256.hexdigest(JSON.generate(rows))}
  end
end
