require_relative '../support/game_option_editor_native'

%w[en pl cs es ru].each do |language|
  NativeOptionTest.language=language
  game=GameRoomGames::ThreeFiveEight.new
  driver=NativeOptionTest::Driver.new(game,creating_table:true)
  NativeOptionTest.assert(!driver.visible?('four_deals_per_player'),'four-player limit visible for classic')
  driver.focus('variant')
  driver.press([40])
  NativeOptionTest.assert(!driver.visible?('card_exchange'),'player exchange visible in mizerka')
  NativeOptionTest.assert(!driver.visible?('four_score_limit'),'four-player score visible in mizerka')
  driver.press([40])
  NativeOptionTest.assert(driver.visible?('four_score_limit') && driver.visible?('four_deals_per_player'),'four-player limits missing')
  NativeOptionTest.assert(driver.visible?('card_exchange'),'four-player exchange setting missing')
  driver.number('four_deals_per_player',6)
  driver.number('four_score_limit',20)
  driver.focus(driver.form.accept_button)
  driver.press([13])
  result=driver.finished.fetch(:game_options)
  NativeOptionTest.assert(result['variant']=='four' && result['four_deals_per_player']==6 && result['four_score_limit']==20,'native editor lost variant/limits')
end
puts 'PASS real native option editor: classic -> mizerka -> four, conditional fields, 24 deals or 20 points, all languages'
