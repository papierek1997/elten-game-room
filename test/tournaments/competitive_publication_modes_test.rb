require_relative '../support/tournament_public_service'
require_relative '../../lib/tournaments/public_service'
include TournamentPublicServiceSupport

sandbox do |context|
  service = context.service
  [['categories','judge_mode','master','rotating',:non_competing_player],
   ['krowa','variant','tower','race',:non_competing_player],
   ['axel_pong','target','unlimited',7,:tournament_point_limit]].each do |id, key, noncompeting, competitive, problem|
    make = lambda do |mode, intent|
      params(id, intent_id:intent, timezone:'UTC', draft:draft(id).merge('players_per_match'=>2, 'game_options'=>{key=>mode}))
    end
    refused = lambda do |&operation|
      writes = context.inserts.size
      begin
        operation.call
        raise 'Noncompeting tournament request unexpectedly succeeded'
      rescue T::Publication::Invalid => error
        raise unless error.code == problem
      end
      raise 'Rejected request performed a write' unless writes == context.inserts.size
    end
    invalid = make.call(noncompeting, "bad-#{id}")
    refused.call { service.publish(**invalid) }
    raise 'Rejected request left a prepared operation' if context.journal.find(kind:'publication', intent_id:invalid[:intent_id])
    permitted = make.call(competitive, "ok-#{id}")
    raise 'Competitive mode unavailable' unless service.publish(**permitted)['status'] == 'confirmed'
    row = service.list['announcements'].find { |item| item['game'] == id }
    amend = invalid.merge(tournament_id:row['__id'], intent_id:"amend-#{id}")
    refused.call { service.edit_tournament(**amend) }

    # An intent prepared by an older client must remain reconcilable;
    # dates/notes on that published mode must still be editable.
    legacy = make.call(noncompeting, "old-#{id}")
    values = T::Publication.from_draft(**legacy.reject { |k,_| k == :intent_id },
      registry:GameRoomGames::CATALOG, publication_key:"old-key-#{id}").to_row
    context.journal.prepare(kind:'publication', intent_id:legacy[:intent_id], values:values)
    raise 'Lost legacy intent' unless service.publish(**legacy)['status'] == 'confirmed'
    prior = service.list['announcements'].find { |item| item['publication_key'] == values['publication_key'] }
    raise 'Old mode hidden' unless prior
    edited = service.edit_tournament(**legacy.merge(tournament_id:prior['__id'], intent_id:"old-notes-#{id}", rules:'Updated notes'))
    raise 'Old mode cannot update notes' unless edited['status'] == 'confirmed'
  end
end
puts 'PASS new competitive publication, blocked co-op/permanent judge before writing, old intent and unchanged games editable'
