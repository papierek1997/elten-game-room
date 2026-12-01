require_relative 'result'
require_relative 'personal'
require_relative '../game_room_ui'
require_relative '../game_room_background'

module GameRoomSportsRankings
  class Screen
    using GameRoomLocalization::Translations

    class Form < GameRoomUI::Form
      attr_accessor :statistics_update
      def update
        super
        statistics_update&.call
      end
    end
    private_constant :Form

    def initialize(program:, game:, service:, today: -> { GameRoomStatistics::Periods.today }, unavailable: -> { nil })
      @program, @game, @service, @today = program, game, service, today
      @user = Session.name.to_s.dup.freeze
      @runtime = program.class.app_runtime if program.class.respond_to?(:app_runtime)
      @closed = false
      @unavailable = unavailable
    end

    def run
      unless @service && @program.class.analytics_enabled?
        alert(text(unavailable_message))
        return
      end
      index = 0
      @player = @user
      loop do
        selected = choose([_('Single'), _('Doubles')], header: @game.name, index: index)
        break if selected.nil?
        index, @mode = selected, selected.zero? ? 'singles' : 'doubles'
        show_statistics
      end
    end

    def close
      @closed = true
      @token&.cancel
      @work&.close
    end

    private

    def current?
      !@closed && @program.class.analytics_enabled? && GameRoomParticipants.same?(@user, Session.name) &&
        (!@runtime || @program.class.app_runtime.equal?(@runtime))
    end

    def text(value); GameRoomContent.utf8(value); end

    def choose(options, header:, index: 0)
      list = ListBox.new(options.map { |option| text(option) }, header: text(header), index: index, quiet: true)
      open_button, back = Button.new(text(_('Open'))), Button.new(text(_('Back')))
      form = GameRoomUI::Form.new([list, open_button, back], program: @program, quiet: true)
      form.accept_button, form.cancel_button = open_button, back
      form.hide(open_button)
      form.hide(back)
      selected = nil
      open_button.on(:press) { selected = list.index; form.resume }
      back.on(:press) { form.resume }
      form.wait
      selected if current?
    end

    def period_labels
      [_('All time'), _('Last 7 days'), _('Last 30 days'), _('Last six months'), _('Last year')]
    end

    def show_statistics
      @player ||= @user
      @generation, @pending_request, @active_request, @report = 0, nil, nil, nil
      @period = ListBox.new(period_labels.map { |label| text(label) }, header: text(_('Period')), quiet: true)
      control = EditBox.new(text(_('Player statistics')), type: EditBox::Flags::ReadOnly | EditBox::Flags::MultiLine,
        text: text(_('Loading statistics')), quiet: true)
      # Everyone the shown player met, below the counters; Enter opens head-to-head.
      @opponents = []
      @opponent_scope = @selected_opponent = nil
      opponents = TableBox.new([_('Opponent'), _('Played'), _('Won'), _('Lost')].map { |label| text(label) }, [],
        header: text(_('Opponents')), empty_label: text(_('Loading statistics')), quiet: true)
      @opponents_control = opponents
      head_to_head = Button.new(text(_('Matches against this opponent')))
      choose_player, own = Button.new(text(_('Choose player'))), Button.new(text(_('My statistics')))
      refresh, back = Button.new(text(_('Refresh'))), Button.new(text(_('Back')))
      @form = Form.new([control, opponents, @period, choose_player, own, refresh, head_to_head, back], program: @program, quiet: true)
      @form.cancel_button, @form.accept_button = back, head_to_head
      @form.hide(head_to_head)
      back.on(:press) { @form.resume }
      head_to_head.on(:press) do
        next unless @form.fields[@form.index].equal?(opponents) && @opponents[opponents.index]
        show_head_to_head(@opponents.fetch(opponents.index))
      end
      choose_player.on(:press) do
        selected = input_user(text(_('Player')))
        next unless current? && selected && !selected.strip.empty?
        @player = selected.strip
        request_results(control)
      end
      own.on(:press) { @player = @user; request_results(control) }
      @period.on(:move) { change_period(control) }
      @work = GameRoomBackground::Work.new
      refresh.on(:press) { request_results(control, fresh: true) }
      @form.statistics_update = -> { receive_results(control) }
      request_results(control)
      @form.wait
    ensure
      @token&.cancel
      @work&.close
      @work = @token = @pending_request = @active_request = @opponents_control = @report = nil
      @form.statistics_update = nil if @form
    end

    def request_results(control, fresh: false)
      return unless current?
      @generation += 1
      @report = nil
      @pending_request = {generation: @generation, player: @player.dup.freeze,
        mode: @mode, fresh: fresh}.freeze
      update_header(control)
      control.set_text(text(_('Loading statistics')))
      show_opponents(nil, text(_('Loading statistics')))
      start_pending
    end

    def update_header(control)
      control.header = text(_('%{player}: %{period}')) % {player: text(@player), period: text(period_labels.fetch(@period.index))}
    end

    def report_for_today?(day)
      day == @today.call
    rescue GameRoomNetworkErrors::ClockUnavailable
      false
    end

    def change_period(control)
      return unless current?
      update_header(control)
      # The current request covers all five periods. Keep only the aggregates
      # for this open form, never the underlying matches or a previous player.
      if @report && report_for_today?(@report.fetch(:day))
        display_period(control)
      elsif !@active_request && !@pending_request
        request_results(control)
      end
    end

    def display_period(control)
      period = @period.index
      row = @report.fetch(:totals).fetch(Personal::PERIODS.fetch(period))
      control.set_text(statistics_text(row || empty_statistics(@player)))
      show_opponents(@report.fetch(:opponents), text(_('No matches against other players')), period: period)
    end

    def start_pending
      return unless current? && @pending_request && !@work.busy?
      request = @pending_request
      token = EltenAPI::Tasks::CancellationToken.new
      return unless GameRoomBackground.admit(@work) do
        token.raise_if_cancelled!
        raise Unavailable, 'Statistics account changed' unless current?
        GameRoomClock.synchronize
        today = @today.call
        totals, personal = @service.store.player_statistics(game: @game.id, mode: request.fetch(:mode), today: today,
          player: request.fetch(:player), cancellation_token: token, fresh: request.fetch(:fresh))
        raise Unavailable, 'Missing statistics response' unless totals.is_a?(Hash) && personal.is_a?(Array)
        {day: today, totals: totals, opponents: personal.reject { |entry| entry.fetch('own') }}
      end
      @active_request, @token, @pending_request = request, token, nil
    end

    def receive_results(control)
      return @form.resume unless current?
      if (outcome = @work.take)
        request, @active_request, @token = @active_request, nil, nil
        value, error = outcome
        if request && request.fetch(:generation) == @generation
          if value && !error
            return request_results(control) unless report_for_today?(value.fetch(:day))
            @report = value
            display_period(control)
          else
            show_error(control, error || Unavailable.new('Missing statistics response'))
          end
          control.focus if @form.fields[@form.index].equal?(control) && @form.game_room_hotkeys_active? && !@form.game_room_background_help?
        end
      end
      start_pending
    end

    def show_error(control, error)
      Log.warning("Player statistics read failed: #{error.class}") if defined?(Log)
      message = text(unavailable_message)
      control.set_text(message)
      show_opponents(nil, message)
    end

    def unavailable_message
      @unavailable.call || _('Player statistics could not be loaded. Check your connection and try Refresh.')
    end

    # Rows count the selected period and omit opponents not met in it; the
    # selection stays on the same opponent.
    def show_opponents(entries, empty, period: 0)
      control = @opponents_control
      return unless control
      scope = [@player.to_s.downcase, @mode]
      if @opponent_scope != scope
        @opponent_scope, @selected_opponent = scope, nil
      elsif (current = @opponents[control.index])
        @selected_opponent = current.fetch('players').map(&:downcase).sort
      end
      key = Personal::PERIODS.fetch(period)
      @opponents = (entries || []).select { |entry| entry.fetch('periods').fetch(key).values.sum.positive? }
      control.rows = @opponents.map do |entry|
        counts = entry.fetch('periods').fetch(key)
        [entry_name(entry), (counts.fetch('won') + counts.fetch('lost')).to_s, counts.fetch('won').to_s, counts.fetch('lost').to_s]
      end
      control.empty_label = empty
      control.reload
      control.index = @opponents.index { |entry| entry['players'].map(&:downcase).sort == @selected_opponent } || 0
      @selected_opponent = @opponents[control.index]&.fetch('players')&.map(&:downcase)&.sort if entries
    end

    # A doubles opponent is a pair, named by both members.
    def entry_name(entry)
      first, second = entry.fetch('players').map { |name| text(name) }
      second ? text(_('%{first} and %{second}')) % {first: first, second: second} : first
    end

    def show_head_to_head(entry)
      lines = Personal::PERIODS.each_with_index.map do |period, index|
        counts = entry.fetch('periods').fetch(period)
        text(_('%{period}: won %{won}, lost %{lost}, played %{played}')) % {period: text(period_labels.fetch(index)),
          won: counts.fetch('won'), lost: counts.fetch('lost'), played: counts.fetch('won') + counts.fetch('lost')}
      end
      header = text(_('%{player} against %{opponent}')) % {player: text(@player), opponent: entry_name(entry)}
      field = EditBox.new(header, type: EditBox::Flags::ReadOnly | EditBox::Flags::MultiLine, text: lines.join("\n"), quiet: true)
      back = Button.new(text(_('Back')))
      form = GameRoomUI::Form.new([field, back], program: @program, quiet: true)
      form.cancel_button = back
      back.on(:press) { form.resume }
      form.wait
    end

    def empty_statistics(user)
      {'user'=>user, 'won'=>0, 'lost'=>0, 'scored'=>0, 'conceded'=>0}
    end

    def statistics_text(row)
      [text(_('Matches played: %{count}')) % {count: row.fetch('won') + row.fetch('lost')},
        text(_('Matches won: %{count}')) % {count: row.fetch('won')},
        text(_('Matches lost: %{count}')) % {count: row.fetch('lost')},
        text(_('Match balance: %{count}')) % {count: row.fetch('won') - row.fetch('lost')},
        text(_('Goals scored: %{count}')) % {count: row.fetch('scored')},
        text(_('Goals conceded: %{count}')) % {count: row.fetch('conceded')},
        text(_('Goal balance: %{count}')) % {count: row.fetch('scored') - row.fetch('conceded')}].join("\n")
    end

  end
end
