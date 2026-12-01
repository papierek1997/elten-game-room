require_relative '../game_surfaces/specifications'
require_relative '../game_surfaces/realtime_information'
require_relative '../game_score_targets'
require_relative '../axel_pong/score_text'
require_relative 'document'

module GameRoomRecordings
  class Information
    using GameRoomLocalization::Translations

    def initialize(player)
      @player=player
    end

    def players
      @player.players
    end

    def teams
      Document.frame_teams(@player.frame,player_count:players.size,fallback:@player.metadata.dig('options','team_seats'))
    end

    def score_labels
      return GameRoomPong::ScoreText.labels(players,teams) if @player.metadata['game']=='axel_pong'
      return players if players.size==2
      [0,1].map do |team|
        players.each_index.filter_map { |seat| players[seat] if teams[seat]==team }.join(', ')
      end
    end

    def perspectives
      if @player.metadata['game']=='axel_pong'
        players.each_with_index.map { |name,seat| [seat,name] }
      else
        score_labels.each_with_index.map { |name,team| [teams.index(team),name] }
      end
    end

    def perspective_index
      perspectives.index { |seat,_| @player.metadata['game']=='axel_pong' ? seat==@player.seat : teams[seat]==teams[@player.seat] }
    end

    def message(command)
      frame=@player.frame
      return unless frame
      snapshot=frame['snapshot']
      if @player.metadata['game']=='axel_pong'
        spec=GameSurfaces::PongSpec.new(players:players,viewer:nil,scores:frame['scores'],
          score_labels:players.size==4 ? score_labels : nil,
          score_target_text:GameRoomScoreTargets.pong_text(@player.metadata['options']))
        GameSurfaces::RealtimeInformation.pong(command,spec:spec,snapshot:snapshot,listening_seat:@player.seat)
      else
        spec=GameSurfaces::AudioBallSpec.new(players:players,viewer:nil,scores:frame['scores'],
          sets:frame['sets'],teams:teams,score_labels:score_labels,
          score_target_text:GameRoomScoreTargets.ball_text(@player.metadata['options']))
        GameSurfaces::RealtimeInformation.audio_ball(command,spec:spec,snapshot:snapshot)
      end
    end
  end
end
