require_relative "game_room_ui"
require_relative "game_room_background"

class GameRoomPresenceScreen
  using GameRoomLocalization::Translations

  def initialize(program:, reader:, valid: -> { true }, unavailable: -> { nil })
    @program, @reader, @valid = program, reader, valid
    @unavailable = unavailable
  end

  def run
    @work = GameRoomBackground::Work.new
    @loading = GameRoomContent.utf8(_("Loading statistics"))
    @summary = EditBox.new(GameRoomContent.utf8(_("Current room activity")),
      type: EditBox::Flags::ReadOnly | EditBox::Flags::MultiLine,
      text: @loading, quiet: true)
    refresh = Button.new(GameRoomContent.utf8(_("Refresh")))
    back = Button.new(GameRoomContent.utf8(_("Back")))
    @form = GameRoomUI::StatisticsForm.new([@summary, refresh, back], program: @program, quiet: true)
    @form.close_unless(&@valid)
    @form.cancel_button = back
    @form.statistics_update = method(:update)
    refresh.on(:press) { request_data }
    back.on(:press) { close; @form.resume }
    request_data
    @form.wait
  ensure
    close
  end

  private

  def request_data
    return if @closed || @token || !@valid.call
    @summary.set_text(@loading) unless @summary.text == @loading
    token = @token = EltenAPI::Tasks::CancellationToken.new
    @work.start do
      token.raise_if_cancelled!
      @reader.call(token) if @valid.call
    end
  rescue EltenAPI::Tasks::Busy => error
    display(nil, error)
  end

  def update
    return false if @closed
    unless @valid.call && !@work.closed?
      close
      @form.resume
      return false
    end
    return false unless @token
    outcome = @work.take
    display(*outcome) if outcome
    !@token.nil?
  end

  def display(data, error)
    @token = nil
    Log.warning("Room activity read failed: #{error.class}: #{error.message}") if error && defined?(Log)
    @summary.set_text(summary_text(data))
    if @form.fields[@form.index].equal?(@summary) && @form.game_room_hotkeys_active? && !@form.game_room_background_help?
      @summary.focus
    end
  end

  def close
    @closed = true
    @form.statistics_update = nil if @form
    @token&.cancel
    @work&.close
  end

  def summary_text(data)
    lines = if data
      [GameRoomContent.utf8(_("Public rooms: %{count}")) % { count: data.fetch("public_rooms") },
        GameRoomContent.utf8(_("Private rooms: %{count}")) % { count: data.fetch("private_rooms") },
        GameRoomContent.utf8(_("People in rooms: %{count}")) % { count: data.fetch("people") }]
    else
      [GameRoomContent.utf8(@unavailable.call || _("Room activity could not be loaded. Check your connection and try Refresh."))]
    end
    (lines + [
      GameRoomContent.utf8(_("These counts come from recent reports by updated clients. Reports expire after about five to six minutes; rooms without an updated client reporting them may be missing.")),
      GameRoomContent.utf8(_("The people count is the sum of room membership counts: it includes observers and excludes bots. A person in more than one room may be counted more than once. This is not a global online count."))
    ]).join("\n")
  end
end
