# encoding: UTF-8
require_relative 'draft_editor'
require_relative 'local_registration_time'
require_relative 'publication'
require_relative 'tournament_datetime_field'
require_relative 'tournament_dates_editor'
require_relative 'scoring_text'
require_relative 'public_text'
require_relative 'server_capacity'

module GameRoomTournaments
  # Game selection, game options, then tournament rules; no write before publish.
  class TournamentSetupEditor < DraftEditor
    using GameRoomLocalization::Translations
    def initialize(program:, registry:, configure:, publish:, alert:, clock: -> { Time.now.to_i }, publication: nil, publish_label: nil, server_limits: true)
      @publish_label = publish_label
      @server_limits = server_limits
      @clock, @publish_callback = clock, publish
      @initial_publication = publication
      @timing=TournamentDatesEditor.values(publication)
      if publication
        settings = JSON.parse(publication['settings_json'])
        draft = settings.merge('name'=>publication['title'], 'game_id'=>publication['game'], 'windows'=>JSON.parse(publication['schedule_json'])['windows'])
      end
      super(program: program, registry: registry, configure: configure, save: method(:publish_configuration), alert: alert, draft: draft)
    end

    def wait
      unless @initial_publication
        ids=@registry.ids
        games=ListBox.new(ids.map{|id|text(@registry.name(id))},header:text(_("Game")),quiet:true)
        cancel=Button.new(text(_("Cancel")))
        selection=GameRoomUI::Form.new([games,cancel],program:@program,quiet:true)
        selection.cancel_button=cancel
        selection.hide(cancel)
        choosing=false
        games.on(:select) do
          next if choosing
          choosing=true
          begin
            game=@registry.build(ids.fetch(games.index))
            initial=game.new_game_options(game.table_creation_options({}))
            options=@configure.call(game,copy(initial))
            if options
              next unless competitive_setup?(game, options)
              @setup_game_id=game.id
              @prepared_options=copy(options)
              selection.resume
            end
          ensure
            choosing=false
          end
        end
        cancel.on(:press){selection.resume}
        selection.wait
        return nil unless @setup_game_id
      end
      super
    end
    private
    def initialize_game_options
      @options_by_game[@setup_game_id]=copy(@prepared_options) if @prepared_options
    end
    def initialize_form_state; update_match_sizes; end
    def save_label; @initial_publication ? _("Save tournament changes") : (@publish_label || _("Publish in local test")); end
    def format_values; ['round_robin','groups_knockout']; end
    def format_labels; [_("Round robin"),_("Groups and knockout")]; end
    def rematch_values; [false,true]; end
    def rematch_labels; [_("No"),_("Yes")]; end
    def selected_game; @registry.build(@setup_game_id || @initial_publication.fetch('game')); end
    def update_group_fields
      super
      [@advancement, @group_count, @group_places].each { |field| @form.hide(field) }
      [@knockout_rematch, @final_rematch].compact.each do |field|
        groups_selected? ? @form.show(field) : @form.hide(field)
      end
      [[@knockout_rematch,@knockout_target],[@final_rematch,@final_target]].each do |mode,target|
        next unless target
        groups_selected? && mode.index==2 ? @form.show(target) : @form.hide(target)
      end
    end
    def setup_fields(fields)
      @games.options=@ids.map{|id|text(@registry.name(id))}
      @games.index=@draft ? (@ids.index(@draft['game_id']) || 0) : 0
      settings = @initial_publication ? JSON.parse(@initial_publication['settings_json']) : {}
      @organizer_notes = EditBox.new(text(_("Organizer's notes (optional)")),
        type: EditBox::Flags::MultiLine, text: @initial_publication ? ScoringText.notes(@initial_publication['rules']) : '', max_length: 4000, quiet: true)
      modes=[text(_("No")),text(_("Yes")),text(_("Play until a specified number of wins"))]
      @knockout_rematch = ListBox.new(modes, header: text(_("Return matches in knockout rounds")), index: settings['knockout_wins_to'] ? 2 : settings['knockout_rematch'] ? 1 : 0, quiet: true)
      @final_rematch = ListBox.new(modes.dup, header: text(_("Return match in the final")), index: settings['final_wins_to'] ? 2 : settings['final_rematch'] ? 1 : 0, quiet: true)
      @knockout_target=EditBox.new(text(_("Wins required in knockout rounds")),text:(settings['knockout_wins_to'] || 2).to_s,quiet:true)
      @final_target=EditBox.new(text(_("Wins required in the final")),text:(settings['final_wins_to'] || 2).to_s,quiet:true)
      [@knockout_rematch,@final_rematch].each{|mode|mode.on(:move){interaction{update_group_fields}}}
      @suggested_limit = '16'
      @count = EditBox.new(text(_("Participant limit (maximum 128)")), text: @suggested_limit, quiet: true)
      @seat_counts = (2..8).to_a
      @seats = ListBox.new(@seat_counts.map(&:to_s), header: text(_("Players per match")), index: 0, quiet: true)
      @pairing = ListBox.new([text(_("All possible compositions")), text(_("Rotating compositions; equal appearances"))],
        header: text(_("Multiplayer pairings")), index: 0, quiet: true)
      if @initial_publication
        settings = JSON.parse(@initial_publication['settings_json'])
        @count.set_text((settings['participant_limit'] || 16).to_s)
        @seats.index = @seat_counts.index(settings['players_per_match']) || 0
        @pairing.index = %w[all_combinations balanced_cycle].index(settings['pairing']) || 0
      end
      dates=Button.new(text(_("Dates and playing hours")))
      dates.on(:press) do
        interaction do
          result=TournamentDatesEditor.new(program:@program,values:@timing,alert:@alert,clock:@clock).run
          @timing=result if result
          @form.focus
        end
      end
      @games.on(:move) do
        interaction do
          update_match_sizes
        end
      end
      @seats.on(:move) { interaction { update_pairing_field } }
      enrollment=GameRoomUI::HelpText.new(text(_("Organizer")),type:EditBox::Flags::ReadOnly,
        text:text(_("Publishing also enrolls you as a participant. You can withdraw before the tournament starts.")),quiet:true) unless @initial_publication
      back=Button.new(text(_("Back"))) unless @initial_publication
      back&.on(:press) { interaction { configure_settings; @form.focus } }
      [@name, @organizer_notes, @format, @rematch, @knockout_rematch, @knockout_target, @final_rematch, @final_target, @count, @seats, @pairing,
        (@initial_publication ? fields[2] : nil),dates,enrollment,@advancement, @group_count, @group_places, back, fields[-2], fields[-1]].compact
    end
    def configure_settings
      game = selected_game
      previous = options_for(game) if game
      super
      @options_by_game[game.id] = previous if game && !competitive_setup?(game, options_for(game))
      update_match_sizes
    end
    def setup_counts(game, options)
      ServerCapacity.supported_player_counts(game: game, options: options).select do |count|
        count.between?(2, 8) && !ServerCapacity.publication_problem(game: game, options: options, player_count: count, previous: @initial_publication)
      end
    end
    def competitive_setup?(game, options)
      return true unless setup_counts(game, options).empty?
      count = ServerCapacity.supported_player_counts(game: game, options: options).first
      problem = game.tournament_publication_problem(player_count: count, options: options) if count
      @alert.call(text(ServerCapacity.publication_message(problem)))
      false
    end
    def update_match_sizes
      game = selected_game
      return unless game
      previous = @seat_counts[@seats.index]
      @seat_counts = setup_counts(game, options_for(game))
      @seats.options = @seat_counts.map(&:to_s)
      @seats.index = @seat_counts.index(previous) || 0
      @seat_counts.size == 1 ? @form.hide(@seats) : @form.show(@seats)
      update_pairing_field
    end
    def update_pairing_field
      count = @seat_counts[@seats.index]
      count && count > 2 ? @form.show(@pairing) : @form.hide(@pairing)
      return unless count && @server_limits && !@initial_publication && @format.index == 0 && @pairing.index == 0
      return unless @count.text == @suggested_limit # Preserve an organizer's own limit.
      game = selected_game
      suggestion = ServerCapacity.default_participant_limit(game: game, options: options_for(game), seats: count).to_s
      @count.set_text(@suggested_limit = suggestion) unless suggestion == @suggested_limit
    end
    def apply_group_settings(draft)
      # This form does not offer a choice of qualification rules for existing groups.
      if @draft && @draft['format'] == 'groups_knockout'
        Publication::ADVANCEMENT_SETTINGS.each { |key| draft[key] = @draft[key] }
      else
        draft.merge!('group_advancement' => GroupAdvancement::COMPACT, 'group_count' => nil, 'places_per_group' => nil)
      end
      draft.merge!('knockout_rematch' => @knockout_rematch.index == 1, 'final_rematch' => @final_rematch.index == 1)
      [['knockout_wins_to',@knockout_rematch,@knockout_target],['final_wins_to',@final_rematch,@final_target]].each do |key,mode,field|
        next unless mode.index==2
        value=text(field.text).strip
        raise Publication::Invalid,:invalid_win_target unless value.match?(/\A[0-9]{1,2}\z/) && value.to_i.between?(1,99)
        draft[key]=value.to_i
      end
    end

    def publish_configuration(attributes)
      if @submitted
        @alert.call(text(_("Publication not confirmed. Check Operations before trying again.")))
        return nil
      end
      raw = text(@count.text).strip
      raise Publication::Invalid, :invalid_participant_limit unless raw.match?(/\A[0-9]{1,3}\z/) && raw.to_i.between?(2, 128)
      opens=@timing['opens'] || @clock.call
      closes=@timing['closes']
      windows=@timing['windows']
      count = @seat_counts[@seats.index]
      game = @registry.build(attributes['game_id'])
      unless count
        candidate = ServerCapacity.supported_player_counts(game: game, options: attributes['game_options']).first
        problem = game.tournament_publication_problem(player_count: candidate, options: attributes['game_options']) if candidate
        raise Publication::Invalid, (problem || :unsupported_match_size)
      end
      previous = @initial_publication && JSON.parse(@initial_publication['settings_json']).fetch('game_options')
      prepared = game.prepare_tournament_options(@program, attributes['game_options'], existing: previous)
      return nil unless prepared
      attributes = attributes.merge('game_options' => prepared)
      if attributes['format'] == 'groups_knockout'
        game = @registry.build(attributes['game_id'])
        team_size = game.team_size(attributes['game_options'], player_count: count)
        unless (count == 2 && team_size == 0) || (count == 4 && team_size == 2)
          @alert.call(text(_("Groups and knockout currently require two individual players or two fixed pairs per match. Choose round robin for other match sizes.")))
          return nil
        end
      end
      unless @initial_publication
        game = @registry.build(attributes.fetch('game_id'))
        attributes = attributes.merge('game_options' => game.new_game_options(copy(attributes.fetch('game_options'))))
      end
      draft = attributes.merge('players_per_match' => count,
        'pairing' => %w[all_combinations balanced_cycle].fetch(@pairing.index),
        'participant_limit' => raw.to_i, 'windows' => windows,'starts_at'=>@timing['starts'],'deadline_at'=>@timing['deadline'])
      draft['daily_hours']=@timing['daily_hours'] if @timing['daily_hours']
      apply_group_settings(draft) if draft['format'] == 'groups_knockout'
      rules = text(@organizer_notes.text)
      rules = ScoringText::DEFAULT if rules.strip.empty?
      timezone = @timing.fetch('timezone', 'UTC')
      key = @initial_publication ? @initial_publication.fetch('publication_key') : ServerCapacity::PREFLIGHT_KEY
      policy = @initial_publication ? JSON.parse(@initial_publication.fetch('settings_json'))['registration_policy'] : Publication::REGISTRATION_POLICY
      publication = Publication.from_draft(draft: draft, registry: @registry, publication_key: key, rules: rules,
        registration_opens_at: opens, registration_closes_at: closes, timezone: timezone, registration_policy: policy)
      ServerCapacity.validate_content!(publication.to_row, registry: @registry) if @server_limits
      @submitted = true
      result = @publish_callback.call(draft: draft, rules: rules, registration_opens_at: opens,
        registration_closes_at: closes, timezone: timezone)
      unless result && result['status'] == 'confirmed'
        @alert.call(text(_("Publication not confirmed. Check Operations before trying again.")))
        return nil
      end
      notice = PublicText.organizer_enrollment_notice(result['organizer_registration'])
      @alert.call(notice) if notice
      result
    rescue Publication::Invalid, LocalRegistrationTime::Invalid => error
      message=ServerCapacity.rejection_message(error) || TournamentDatesEditor.validation_message(error.code) || case error.code
      when :invalid_participant_limit then _("Participant limit: enter a number from 2 to 128.")
      when :invalid_win_target then _("Required wins: enter a number from 1 to 99.")
      when :invalid_name,:invalid_title then _("Tournament name: enter a name.")
      when :invalid_group_configuration then _("These group settings do not fit the participant limit. Change the limit or choose round robin.")
      else _("Check tournament settings and dates: %{reason}")
      end
      @alert.call(text(message)%{reason:error.code})
      nil
    end
  end
end
