# encoding: UTF-8
require 'digest'
require 'json'
require 'securerandom'
require_relative 'text'
require_relative 'languages'
require_relative '../game_room_localization'
require_relative '../../content/mania_pisania_texts'
require_relative '../../content/mania_pisania_texts_en'
require_relative '../../content/mania_pisania_texts_cs'
require_relative '../../content/mania_pisania_texts_es'
require_relative '../../content/mania_pisania_texts_ru'

module GameRoomTyping
  # Imported texts and reading progress remain in the local program data folder.
  # Importing is local; the game controls when others can hear or use a text.
  class TextLibrary
    using GameRoomLocalization::Translations
    STORE = 'mania_pisania/texts.json'.freeze
    MAX_BYTES = 1_000_000

    def self.valid_written_text?(value)
      value.is_a?(String) && value.bytesize <= MAX_BYTES && value.valid_encoding? &&
        (value.encoding == Encoding::UTF_8 || value.ascii_only?)
    end
    BUILTIN = BuiltinTexts::STORIES.merge(
      BuiltinTextsEN::STORIES.transform_keys { |id| id + '_en' },
      BuiltinTextsCS::STORIES.transform_keys { |id| id + '_cs' },
      BuiltinTextsES::STORIES.transform_keys { |id| id + '_es' },
      BuiltinTextsRU::STORIES.transform_keys { |id| id + '_ru' }
    ).freeze

    def self.language
      %w[en pl cs es ru].include?(GameRoomLocalization.primary_language) ? GameRoomLocalization.primary_language : 'en'
    end

    def self.builtin_texts
      BUILTIN.select { |id, _| Languages.visible.include?(Languages.text_language(id)) }
    end

    def self.default_text
      builtin_texts.keys.find { |id| Languages.text_language(id) == language } || builtin_texts.keys.first
    end

    def initialize(program)
      @program = program
      raw = program.read_json(STORE, default: {})
      @records = raw.is_a?(Hash) && raw['texts'].is_a?(Hash) ? raw['texts'] : {}
      @progress = raw.is_a?(Hash) && raw['progress'].is_a?(Hash) ? raw['progress'] : {}
      @word_counts = {}
    end

    def entries(include_id: nil, progress: true)
      languages = Languages.visible
      builtin = BUILTIN.filter_map do |id, item|
        key = "builtin:#{id}"
        next unless key == include_id || languages.include?(Languages.text_language(id))
        entry(key, item, imported: false, progress: progress)
      end
      imported = @records.filter_map do |id, item|
        next unless id == include_id || languages.include?(item.fetch('language') { self.class.language })
        entry(id, item, imported: true, progress: progress)
      end
      builtin + imported.sort_by { |item| item['title'].downcase }
    end

    def fetch(id)
      key = id.to_s
      if key.start_with?('builtin:')
        BUILTIN[key.delete_prefix('builtin:')]
      else
        @records[key]
      end
    end

    def import_file(path)
      source = File.expand_path(path.to_s)
      raise ArgumentError, _('Choose a UTF-8 text file.') unless File.file?(source) && File.extname(source).downcase == '.txt'
      raise ArgumentError, size_limit_message if File.size(source) > MAX_BYTES

      text = File.binread(source).force_encoding(Encoding::UTF_8)
      import_text(text, title: File.basename(source, File.extname(source)))
    end

    def import_text(value, title: nil, update_title: false)
      text = value.to_s.dup.force_encoding(Encoding::UTF_8)
      raise ArgumentError, size_limit_message if text.bytesize > MAX_BYTES
      raise ArgumentError, _('The text file must be UTF-8.') unless text.valid_encoding?
      text = text.gsub("\r\n", "\n").strip
      raise ArgumentError, _('The file has no words.') if text.empty? || !text.match?(/\S+/)
      document = Document.new(text) # Validate and detect unsupported keyboard characters.

      id = "local:#{Digest::SHA256.hexdigest(text)}"
      label = GameRoomContent.utf8(title.to_s).strip
      label = _('Pasted text') if label.empty?
      label = label.each_char.take(150).join
      update_book(id) do |records, progress|
        unless records.key?(id)
          records[id] = { 'title' => label, 'text' => text, 'language' => self.class.language }
          progress[id] = new_progress
        end
        records[id]['title'] = label if update_title
      end
      @word_counts[id] = document.tokens.length
      id
    end

    def save_progress(id, snapshot)
      key = id.to_s
      return false unless fetch(key)
      update_book(key) do |records, progress|
        # A newer session or a manual reset takes precedence over a stale save.
        return false unless (key.start_with?('builtin:') || records.key?(key)) && progress[key] == @progress[key]
        progress[key] = new_progress.merge(snapshot.to_h.slice('position', 'correct_words', 'mistakes', 'active_seconds'))
      end
    end

    def progress_for(id)
      @progress.fetch(id.to_s, {}).except('revision')
    end

    def reset_progress(id)
      key = id.to_s
      return false unless fetch(key)

      update_book(key) do |records, progress|
        return false unless key.start_with?('builtin:') || records.key?(key)
        progress[key] = new_progress
      end
    end

    def remove(id)
      key = id.to_s
      return false unless @records.key?(key)

      update_book(key) do |records, progress|
        records.delete(key)
        progress.delete(key)
      end
      @word_counts.delete(key)
      true
    end

    private

    # Equal positions do not imply the same reading session. A reset or a
    # delete and reimport may have brought the same book back to page zero.
    def new_progress
      {'revision' => SecureRandom.hex(12)}
    end

    def size_limit_message
      _('Maximum text size: %{bytes} UTF-8 bytes (1000 kB).') % {bytes: MAX_BYTES}
    end

    def entry(id, item, imported:, progress:)
      row = { 'id' => id, 'title' => item.fetch('title').to_s, 'imported' => imported }
      return row unless progress
      position = @progress.fetch(id, {}).fetch('position', 0).to_i
      row['progress'] = if position.positive?
        words = @word_counts[id] ||= Document.new(item.fetch('text')).tokens.length
        (position.to_f / words * 100).round(1)
      else
        0.0
      end
      row
    end

    # Forms and games can outlive each other. Merge under ELTEN's per-file
    # lock and update our snapshot of this book only after a successful write.
    def update_book(key)
      entry = position = nil
      saved = @program.update_json(STORE, default: {}) do |state|
        unless state.is_a?(Hash) && %w[texts progress].all? { |part| state.fetch(part, {}).is_a?(Hash) }
          raise IOError, _('Could not save typing texts.')
        end
        texts = state['texts'] ||= {}
        progress = state['progress'] ||= {}
        yield texts, progress
        entry, position = texts[key], progress[key]
        state
      end
      raise IOError, _('Could not save typing texts.') unless saved
      entry ? @records[key] = entry : @records.delete(key)
      position ? @progress[key] = position : @progress.delete(key)
      true
    end
  end
end
