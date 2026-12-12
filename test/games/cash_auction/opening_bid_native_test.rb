require_relative '../../support/cash_auction_native'

include GameRoomTest::Assertions
rules = GameRoomCashAuction::Rules
game = GameRoomGames::CashAuction.new
context = GameRoomGames::ActionContext.new(now:101)

%w[en pl-PL cs-CZ es-ES ru-RU].each do |language|
  GameRoomLocalization.boot(settings:{'interface_language'=>language, 'known_languages'=>[language]})
  options = game.table_creation_options('content_language_id'=>'en', 'ante'=>300)
  speech_start = SpeechOutput.calls.to_a.size
  fixture = CashAuctionNative::Fixture.new(options:options)
  begin
    input = fixture.input
    assert_equal(['300', 0, 3], [input.text, input.index, input.check])
    assert_equal([[input.header + "... Text field: \n300", 1, true]], SpeechOutput.calls.drop(speech_start))
    driver = fixture.instance_variable_get(:@driver)
    driver.frame(fixture.form, driver.tap(0x32), characters:'299')
    assert_equal('299', input.text, 'Typing did not replace the suggestion')
    fixture.press(13)
    refused = fixture.actions.last
    status, plan = fixture.game.action_for(refused, fixture.replay, 'Alice', context:context)
    assert_equal([:invalid_bet, nil], [status, plan])
    error = fixture.game.move_error_for(status, replay:fixture.replay, actor:'Alice')
    assert(error.include?('300') && error.include?('9700'), 'Opening refusal omitted the inclusive limits')
    assert(!error.include?('%{'), 'Opening refusal contains unexpanded placeholders')
    assert(language == 'en' || !error.start_with?('Enter an amount'), 'Opening refusal is untranslated')
    assert(fixture.surface.action_rejected(refused, status), 'The below-minimum opening stayed in the editor')
    assert_equal(['300', 0, 3], [input.text, input.index, input.check])
    assert_equal([:game, 0], fixture.layout.focus_location)
    fixture.press(13)
    accepted = fixture.actions.last
    assert_equal('300', accepted['answer'], 'Enter alone did not submit the minimum')
    assert_equal(:ok, fixture.game.action_for(accepted, fixture.replay, 'Alice', context:context).first)
    assert(rules.bid!(fixture.state, 0, 300, now:101, revision:1), 'Reducer refused the minimum opening')
    assert(fixture.surface.action_accepted(accepted), 'Accepted opening did not acknowledge the editor')
    fixture.refresh
    assert(input.equal?(fixture.input), 'Opening replaced the native input control')
    assert_equal(['375', 0, 3], [input.text, input.index, input.check])
    assert_equal([:game, 0], fixture.layout.focus_location)
    fixture.type('374')
    fixture.press(13)
    equal_bid = fixture.actions.last
    status, plan = fixture.game.action_for(equal_bid, fixture.replay, 'Alice', context:context)
    assert_equal([:invalid_bet, nil], [status, plan])
    message = fixture.game.move_error_for(status, selection:equal_bid, replay:fixture.replay, actor:'Alice')
    assert(message.include?('375') && !message.include?('%{'), 'Raise refusal omitted the current minimum')
    assert(language == 'en' || !message.start_with?('Minimum bid:'), 'Untranslated raise limit')
    assert(fixture.surface.action_rejected(equal_bid, status), 'A rejected raise stayed in the editor')
    assert_equal(['375', 0, 3], [input.text, input.index, input.check])
    fixture.press(13)
    assert_equal(:ok, fixture.game.action_for(fixture.actions.last, fixture.replay, 'Alice', context:context).first,
      'The native editor rejected the exact minimum')
  ensure
    fixture.close
  end

  short = CashAuctionNative::Fixture.new(options:options.merge('starting_points'=>599))
  begin
    status_field = short.game.surface_spec(short.replay, 'Alice')
    assert_equal(:information, status_field.mode)
    short.press(0x41)
    assert_equal([], short.actions, 'An unavailable shortcut sent a bid')
    error = short.game.move_error_for(:invalid_bet, replay:short.replay, actor:'Alice')
    assert(error.include?('300'), 'A short balance refusal omitted the opening minimum')
    assert(!error.include?(' A '), 'A short balance refusal recommends an unavailable all-in')
    assert(language == 'en' || !error.start_with?('You do not have enough'), 'Short-balance refusal is untranslated')
    assert(status_field.value.include?(error), 'Waiting player did not hear why bidding was unavailable')
  ensure
    short.close
  end

  limited = CashAuctionNative::Fixture.new(options:options.merge('starting_points'=>850, 'ante'=>100))
  begin
    field = limited.input
    original = field.header
    spoken = SpeechOutput.calls.size
    assert(rules.bid!(limited.state, 1, 500, now:101, revision:1), 'First rival bid failed')
    limited.refresh
    assert(field.equal?(limited.input), 'The other bid replaced the field')
    assert_equal(['550', 0, 3], [field.text, field.index, field.check])
    assert_equal(spoken, SpeechOutput.calls.size, 'The field was announced again')
    limited.type('560')
    limited.type('550') # Re-enter the old minimum as an explicit draft.
    limited.press(0x41, modifiers:[0x11])
    assert(rules.bid!(limited.state, 2, 700, now:102, revision:2), 'Second rival bid failed')
    limited.refresh
    assert_equal('550', field.text, 'Repricing overwrote the draft')
    assert(field.header != original, 'The only remaining option was not marked as all-in')
    assert(language == 'en' || !field.header.start_with?('Bid amount'), 'Untranslated all-in label')
    limited.press(13)
    refused = limited.actions.last
    updated = GameRoomGames::ActionContext.new(now:103)
    status, = limited.game.action_for(refused, limited.replay, 'Alice', context:updated)
    assert_equal(:invalid_bet, status)
    assert(limited.surface.action_rejected(refused, status), 'Refused bid was not reset')
    assert_equal(['750', 0, 3], [field.text, field.index, field.check])
    limited.press(13)
    status, plan = limited.game.action_for(limited.actions.last, limited.replay, 'Alice', context:updated)
    assert_equal(:ok, status)
    assert_equal('all_in', plan.events.first.action)
  ensure
    limited.close
  end
end

puts 'PASS Cash Auction native editor in five languages: selected minimum, Enter, typed replacement, short opening, inclusive raises and retained focus'
