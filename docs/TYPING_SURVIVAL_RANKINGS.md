# Deploying Typoholism Survival leaderboards

The owner deploys the tables on the existing PowerGames server application
after loading the version with this feature. The declaration is
`GameRoomTyping::SurvivalRankings::TABLES`, included in
`EltenGameRoom::SERVER_TABLES`.

| Table | Visibility | Contents |
| --- | --- | --- |
| `typing_survival_records` | `shared`, with sharing permissions disabled | Private records owned by the account that earned them |
| `typing_survival_scores` | `public` | Scores the player agreed to publish |

Both tables use the same schema.

- Set `unique_per_user` to `false`.
- Add `difficulty` as `string:8` and `score` as `integer`.
- Grant `select` and `insert`. The app uses append-only rows.
- Add the composite index `["difficulty", "score"]` and set
  `limits.max_select_limit` to `100`.
- Keep table protection enabled on the application.

The leaderboard uses the highest count of correctly typed words in a single
completed round. The existing `score` column stores the count as a whole
number under `w:easy`, `w:medium` or `w:hard`. Older point-based rows use
`easy`, `medium` and `hard`, so the word-count leaderboards start empty.
Elten supplies the inserting account. Existing deployments with both tables
can use their current schema.

## Preview and apply

In the authenticated Elten Ruby context for the PowerGames owner, inspect the
live schema and preview the full application declaration.

```ruby
require 'pp'
app = EltenGameRoom
client = EltenLink::Client.new
uuid = app.server_app_uuid
live = EltenLink::Apps.schema(client, uuid)
pp live
pp app.preview_server_schema
```

Confirm that the preview lists exactly the two table additions above. Check
the live schema revision and verify that the preview preserves every existing
table, its rows and shares. If the preview disagrees, reconcile the declaration
against the current server schema before applying it.

Set `reviewed_revision` to the schema revision in the reviewed live state.
Apply using that revision, then read the schema back to verify both table
definitions.

```ruby
app.update_server_schema!(expected_schema_revision: reviewed_revision)
tables = EltenLink::Apps.schema(client, uuid).dig('data', 'server', 'tables')
pp tables.slice('typing_survival_records', 'typing_survival_scores')
```

## Verify in ELTEN

Play a three-round Survival match at one difficulty. The first personal record
offers publication after the third round. Decline, then repeat the same score
on that account in another client. The private record still applies. Beat the
record in a later match, accept publication, and open **Leaderboards →
Typoholism** to check the published score under the chosen difficulty. A second
account and the other difficulties have independent records.
