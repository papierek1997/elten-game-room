module GameRoomDeathmatch
  module ProgressionSchema
    # Separate diagnostic app while Deathmatch remains unreleased. No changes
    # to the Power Games declaration or its protected production tables.
    TABLES = {
      'deathmatch_xp' => {
        'visibility' => 'public',
        'columns' => {'event_key' => 'string:64', 'account' => 'string:64', 'day' => 'string:10',
          'season' => 'string:16', 'kind' => 'string:16', 'payload' => 'string:2048'},
        'permissions' => %w[select insert],
        'indexes' => [['event_key'], ['account'], ['season', 'kind']],
        'limits' => {'max_select_limit' => 1000}
      },
      'deathmatch_seasons' => {
        'visibility' => 'public',
        'columns' => {'season' => 'string:16', 'payload' => 'string:2048'},
        'permissions' => %w[select insert update delete], 'indexes' => [['season']],
        'limits' => {'max_select_limit' => 1000}
      },
      'deathmatch_challenges' => {
        'visibility' => 'public',
        'columns' => {'challenge' => 'string:64', 'season' => 'string:16', 'payload' => 'string:2048'},
        'permissions' => %w[select insert update delete], 'indexes' => [['season'], ['challenge']],
        'limits' => {'max_select_limit' => 1000}
      }
    }.freeze
  end
end
