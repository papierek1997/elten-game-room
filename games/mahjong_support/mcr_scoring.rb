# frozen_string_literal: true
require_relative 'mcr_policy'

module GameRoomMahjong
  # Pure end-to-end scoring pipeline used by the internal TableRound.
  # Catalog release still requires independent rule-profile validation.
  module MCRScoring
    Result = Struct.new(:fan, :flowers, :patterns, :form, :placement, :wait, keyword_init: true)
    module_function

    def score(concealed:, winning_tile:, melds: [], self_draw: false, seat_wind: 27,
        round_wind: 27, flowers: 0, flags: {})
      best = nil
      MCRPatterns.each_scoring_placement(concealed: concealed, winning_tile: winning_tile, melds: melds,
          self_draw: self_draw, seat_wind: seat_wind, round_wind: round_wind, flowers: flowers, flags: flags) do |form, placement, wait, facts|
        selected = MCRPolicy.select(facts)
        selected = [MCRPatterns::Candidate.new(id: 43, points: 8).freeze].freeze if selected.empty?
        fan = selected.sum(&:points)
        next if best && best.fan >= fan
        best = Result.new(fan: fan, flowers: flowers, patterns: selected,
          form: form, placement: placement, wait: wait).freeze
      end
      best && best.fan >= 8 ? best : nil
    end
  end
end
