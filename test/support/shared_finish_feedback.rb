require_relative '../../lib/game_sounds'

# The expected leaders come from each game's scenario (not the model flag
# under test). A tie of all seats is a distinct, soundless outcome.
module SharedFinishFeedback
  def self.check(game, previous, final, leaders)
    raise 'Not a real finishing transition' unless previous && !previous.finished? && final.finished?
    text = leaders.empty? ? 'The game ended in a draw.' : "Winners: #{leaders.join(', ')}"
    raise "Wrong #{game.id} result" unless game.result_text(final) == text &&
      final.history.select { |line| line.kind == :result }.map(&:text) == [text]
    (final.players + ['Observer']).each do |viewer|
      expected = unless leaders.empty? || viewer == 'Observer'
        leaders.include?(viewer) ? 'win_party' : 'lose_party'
      end
      raise "Wrong #{game.id} cue for #{viewer}" unless GameRoomSounds.result_cue(game, previous, final, viewer) == expected
      raise "Cold #{game.id} replay spoke a result" unless GameRoomSounds.result_cue(game, nil, final, viewer).nil?
    end
  end
end
