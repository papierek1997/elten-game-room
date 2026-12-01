require_relative 'ui_dialogs'
require_relative 'view_refresh'
module GameRoomTournaments
  class TournamentInvitationScreen < Dialogs::Window
    using GameRoomLocalization::Translations
    def initialize(program:, workspace:, owner:, publication:, clock:)
      @program, @workspace, @owner, @publication, @clock = program, workspace, owner, publication, clock
    end
    private
    def build_form
      return unless @owner.check && @owner.current.downcase == @publication['__insertion_user'].downcase
      @list = ListBox.new([], header: text(_("Invited users")), quiet: true)
      back = button(_("Back"))
      make_form([@list, back], cancel: back)
      reference = {'author'=>@publication['__insertion_user'].downcase, 'publication_key'=>@publication['publication_key']}
      @view_refresh = ViewRefresh.new(@program, reference: reference) { interaction(focus: false) { refresh } }
      @form.hub_update = lambda do
        next if @busy || @finished
        @view_refresh.tick
        update_list if @next_change && @clock.call >= @next_change
      end
      @form.hide(back)
      @list.on(:select) { interaction { person = @entries[@list.index]; @program.send(:usermenu, person['username']) if person && @owner.check } }
      @list.bind_context { |menu| menu.option(text(_("Refresh")), nil, 'r') { interaction { refresh } } }
      refresh
    end
    def refresh
      @view_refresh&.acknowledge
      data = @workspace.load
      return unless data && @owner.check
      @row = data['announcements'].find { |item| item['__id'] == @publication['__id'] && item['publication_key'] == @publication['publication_key'] }
      members = data['members'].select { |person| person['tournament_id'] == @publication['__id'] }.map { |person| person['account'] }
      @unresolved = data.fetch('invitations', []).select do |entry|
        @row && entry['tournament_id'] == @row['__id'] && !entry['resolved'] && !members.include?(entry['account'])
      end
      update_list
    end
    def update_list
      now = @clock.call
      @next_change = @row && [@row['registration_opens_at'], TournamentTiming.closes_at(@row)].compact.select { |at| at > now }.min
      open = @row && TournamentTiming.registration_open?(@row, now)
      @entries = @unresolved.select { |entry| open || entry['status'] == 'declined' }
      @list.update_options(@entries.map { |entry| text(entry['username']) + text(' — ') + text(entry['status'] == 'declined' ? _("Declined") : _("Pending")) },
        keys: @entries.map { |entry| entry['account'] })
    end
  end
end
