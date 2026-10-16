require_relative 'reward_event'
require_relative 'test_progression'
require_relative '../game_room_clock'

module GameRoomDeathmatch
  module ProgressionClient
    using GameRoomLocalization::Translations
    def bind_table_context(private_table:)
      @private_table = private_table == true
    end

    private

    def profession_unlocked?(seat, profession)
      required = Progression::PROFESSION_LEVELS[profession]
      return false unless required && @players[seat]
      return true if required == 1
      return true if @progression.is_a?(TestProgression) && @progression.unlock_professions?
      profile = @progression&.profile(@players[seat])
      profile && profile[:main][:level] >= required
    end

    def progression_description
      return _('Experience is unavailable. You can play as Soldier.') unless @progression
      profile = @progression.profile(@viewer)
      unless profile
        return _('Experience is temporarily unavailable. You can play as Soldier.') if @progression.last_error
        return _('Loading experience. You can play as Soldier while waiting.')
      end
      main, seasonal = profile.values_at(:main, :seasonal)
      text = _('%{total} XP. Level %{level}: %{progress} of %{required} XP. Seasonal level %{seasonal}: %{season_progress} of %{season_required} XP.') % {
        total: Progression.display(profile[:total]), level: main[:level],
        progress: Progression.display(main[:progress]), required: Progression.display(main[:required]),
        seasonal: seasonal[:level], season_progress: Progression.display(seasonal[:progress]),
        season_required: Progression.display(seasonal[:required])}
      badges = @progression.campaign&.badges(profile, language: GameRoomLocalization.primary_language)
      awards = Array(badges).map { |badge| "%{title} (%{season})" % badge }
      text += ' ' + (_('Badges: %{badges}.') % {badges: awards.join(', ')}) unless awards.empty?
      text = [text, progression_eligibility].reject(&:empty?).join(' ')
      @progression.is_a?(TestProgression) ? GameRoomContent.utf8(_('TEST. %{description}')) % {description: text} : text
    end

    def progression_eligibility
      return '' unless @replay
      seats = @players.each_index.select { |seat| @game.active_seat?(@replay.state, seat) }
      return _('No XP while bots are playing.') if seats.any? { |seat| bot_seat?(@players[seat]) }
      return _('At least two human players are needed to earn XP.') if seats.length < 2
      notices = []
      notices << _('Developer test match. No real XP is awarded.') if @progression.is_a?(TestProgression)
      notices << _('Private table: half XP.') if @private_table
      profile = @progression&.profile(@viewer)
      opponents = seats.reject { |seat| seat == @side || @teams && @side && @teams[seat] == @teams[@side] }
      if @side && profile && !opponents.empty? && opponents.all? { |seat|
          other = @progression.profile(@players[seat])
          other && profile[:main][:level] - other[:main][:level] >= 20 }
        notices << _('All opponents are at least 20 levels below you: kills give less XP.')
      end
      notices.join(' ')
    end

    def present_progression
      return unless @surface && @surface.respond_to?(:present_progression)
      now = @clock.call
      return if @progression_surface.equal?(@surface) && now < @next_progression_presentation.to_f
      @progression_surface = @surface
      @next_progression_presentation = now + 0.5
      notice = @progression ? progression_eligibility : _('Experience is unavailable. You can play as Soldier.')
      changed = @progression_notice != notice
      @progression_notice = notice
      announcements = @progression ? progression_announcements : []
      announcements.unshift(notice) if changed && !notice.empty?
      @surface.present_progression(@progression&.profile(@viewer), announcements.empty? ? nil : announcements.join(' '))
    end

    def progression_announcements
      messages = []
      profile = @progression.profile(@viewer)
      if profile
        levels = [profile[:main][:level], profile[:season], profile[:seasonal][:level]]
        if @announced_levels && levels != @announced_levels
          messages << (_('Level %{level}. Seasonal level %{seasonal}.') % {level: levels[0], seasonal: levels[2]})
        end
        @announced_levels = levels
      end
      return messages unless @progression.campaign
      @announced_badges ||= {}
      names = Array(@progression_accounts)
      @announced_badges.delete_if { |name, _| !names.include?(name) }
      names.each do |name|
        next if @announced_badges[name]
        other = @progression.profile(name)
        next unless other
        @announced_badges[name] = true
        badge = @progression.campaign.badges(other, language: GameRoomLocalization.primary_language).last
        messages << (_('%{player} joined with the badge %{badge}.') %
          {player: GameRoomContent.utf8(name), badge: GameRoomContent.utf8(badge[:title])}) if badge
      end
      messages
    end

    def progression_activity(dt, inputs)
      return unless @progression && @engine && !@private_table.nil? && @activity_eligible
      @engine.activity_credit ||= ActivityCredit.new
      seats = @engine.activity_credit.advance(dt, @engine.players, inputs)
      return if seats.empty? || @pending_activity
      seats.select! { |seat| @game.active_seat?(@replay.state, seat) && @players[seat] }
      minute = (GameRoomClock.now / 60).floor
      @pending_activity = @game.activity_value(@replay, minute, seats, private_table: @private_table) unless seats.empty?
    rescue GameRoomNetworkErrors::ClockUnavailable
      nil
    end

    def progression_context
      return {} unless host? && @pending_activity
      minute = @pending_activity.to_i
      @pending_activity = nil if @replay.state.fetch(:activity_minute, 0) >= minute
      {'deathmatch_activity' => @pending_activity}
    end

    def progression_kill(kill)
      return unless kill
      if kill[:reward_roster] && kill[:reward_roster] != @game.activity_roster(@replay)
        return RewardEvent.encode(kill)
      end
      return kill[:reward_value] if kill[:reward_value]
      receipt = nil
      if @progression && !@private_table.nil?
        active = @players.each_index.map { |seat| @players[seat].downcase if @game.active_seat?(@replay.state, seat) }
        profiles = active.map { |name| @progression.profile(name) if name && !bot_seat?(name) }
        if active.each_index.all? { |seat| !active[seat] || bot_seat?(active[seat]) || profiles[seat] }
          receipt = {'day' => Progression.day(GameRoomClock.now), 'private' => @private_table,
            'active' => active.map { |name| !name.nil? }, 'levels' => profiles.map { |profile| profile ? profile[:main][:level] : 1 },
            'assists' => Array(kill[:assists])}
        end
      end
      kill[:reward_value] = RewardEvent.encode(kill, receipt)
    rescue GameRoomNetworkErrors::ClockUnavailable
      # Gameplay never waits for a clock or XP lookup. An unranked kill is
      # explicit; do not reconstruct its date or levels using a later match.
      kill[:reward_value] = RewardEvent.encode(kill)
    end

    def queue_progression_kills(kills)
      kills.each do |kill|
        kill[:reward_roster] = @game.activity_roster(@replay)
        progression_kill(kill)
        @pending_kills << kill
      end
    end

    def synchronize_progression(replay)
      # Select once per match, before obtaining any real store/outbox. This
      # works in ordinary editions and survives transfer to a non-dev host.
      identity = [replay.state[:reward_match], replay.state[:options][TestMatch::KEY]]
      if @progression_match != identity
        @progression_match = identity
        @progression = if replay.state[:options].key?(TestMatch::KEY)
          TestProgression.new(identity.last) if TestMatch.valid?(identity.last)
        elsif @program.class.respond_to?(:deathmatch_progression)
          @program.class.deathmatch_progression
        end
        @progression&.request_campaign
        @progression_accounts = []
        @progression_identity = @announced_levels = @announced_badges = nil
      end
      return unless @progression
      accounts = replay.players.each_index.filter_map do |seat|
        name = replay.players[seat]
        name unless bot_seat?(name) || !@game.active_seat?(replay.state, seat)
      end
      @progression_accounts ||= []
      @progression.request_profiles(accounts - @progression_accounts, refresh: true)
      @progression_accounts = accounts
      roster = @game.activity_roster(replay)
      if @activity_roster != roster
        @activity_roster = roster
        @pending_activity = nil
        @engine.activity_credit = ActivityCredit.new if @engine
      end
      @activity_eligible = accounts.length >= 2 && replay.players.each_index.none? do |seat|
        @game.active_seat?(replay.state, seat) && bot_seat?(replay.players[seat])
      end
      if @engine
        @engine.activity_credit = nil unless @activity_eligible
        @engine.activity_credit ||= ActivityCredit.new if @activity_eligible
      end
      rewards = replay.state.fetch(:rewards, [])
      identity = [replay.state[:reward_match], host?]
      if @progression_identity != identity
        @progression_cursor = 0
        @progression_identity = identity
      end
      @progression_cursor ||= 0
      @progression_cursor = 0 if @progression_cursor > rewards.length
      while @progression_cursor < rewards.length
        row = rewards[@progression_cursor]
        # The host publishes all beneficiaries; each participant also queues
        # their own row. Server-ID reduction makes these retries idempotent.
        break if progression_records?(row) && !@progression.record([row])
        @progression_cursor += 1
      end
    end

    def progression_records?(row)
      @progression.is_a?(TestProgression) || host? || row['account'].casecmp?(@viewer)
    end
  end
end
