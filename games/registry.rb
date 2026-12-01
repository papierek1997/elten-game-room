# encoding: UTF-8
require_relative "../lib/game_content"
require_relative "../lib/game_room_localization"

module GameRoomGames
  class Registry
    def initialize(game_types)
      @game_types = {}
      game_types.each do |game_type|
        game = game_type.new
        id = game.id.to_s
        raise ArgumentError, "a game must have an id" if id.empty?
        raise ArgumentError, "duplicate game id: #{id}" if @game_types.key?(id)

        game.card_hand_order if game.respond_to?(:card_hand_order)
        game.rule_book

        @game_types[id] = game_type
      end
    end

    def ids
      language = GameRoomLocalization.primary_language
      @game_types.keys.sort_by { |id| [self.class.sort_key(name(id), language: language), id] }
    end

    # Most accents are secondary (Dáma sorts before Domino). These letters
    # instead follow their base letter as distinct entries in the alphabet.
    # Leave room between successive base weights for Polish ź/ż and Czech ch.
    LETTER_WEIGHTS = {
      'pl'=>{'ą'=>'a', 'ć'=>'c', 'ę'=>'e', 'ł'=>'l', 'ń'=>'n', 'ó'=>'o', 'ś'=>'s', 'ź'=>'z', 'ż'=>'z'},
      'cs'=>{'č'=>'c', 'ch'=>'h', 'ř'=>'r', 'š'=>'s', 'ž'=>'z'},
      'es'=>{'ñ'=>'n'}, 'ru'=>{'ё'=>'е', 'й'=>'и'}
    }.transform_values { |letters| letters.to_h { |letter, base| [letter, base.ord * 4 + (letter == 'ż' ? 2 : 1)] }.freeze }.freeze
    NO_WEIGHTS = {}.freeze

    def self.sort_key(label, language: GameRoomLocalization.primary_language)
      text = label.to_s.dup
      text.force_encoding(Encoding::UTF_8) if text.encoding == Encoding::ASCII_8BIT
      text = text.encode(Encoding::UTF_8, invalid: :replace, undef: :replace).scrub.downcase
      text = UnicodeNormalize.normalize(text, :nfc) unless text.ascii_only?
      weights = LETTER_WEIGHTS.fetch(language, NO_WEIGHTS)
      letters = language == 'cs' ? text.scan(/ch|./m) : text.each_char
      primary = letters.map do |letter|
        weights.fetch(letter) do
          base = letter.ascii_only? ? letter : UnicodeNormalize.normalize(letter, :nfd)
          (base == 'ł' ? 'l' : base).ord * 4
        end
      end
      [primary, text]
    end

    def build(id)
      game_type = @game_types[id.to_s]
      game_type == nil ? nil : game_type.new
    end

    def name(id)
      game = build(id)
      game == nil ? nil : game.name
    end

    def tournament_capabilities(id, options: {})
      game = build(id)
      game && game.tournament_capabilities(options: options)
    end

    def tournament_ids
      ids.select { |id| !tournament_capabilities(id)[:player_counts].empty? }
    end
  end
end
