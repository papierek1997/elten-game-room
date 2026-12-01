require_relative 'session_runner'
require_relative 'clock_event_contract'
require_relative '../../games/tysiac'

module TysiacTalonMatch
  # Natural deals: a surrender puts the next bidder on the barrel; their
  # revealed talon contains two nines. Neither player's hand is manufactured.
  def self.position(three:, weak: false, contested: false)
    game = GameRoomGames::Tysiac.new
    names = three ? %w[Alice Bob Carol] : %w[Alice Bob]
    clock = ClockEventContract::ManualTime.new(1_800_000_000)
    options = game.table_creation_options('variant'=>three ? 'three_players' : 'two_players',
      'talon_size'=>'2','score_limit'=>200,'redeal_four_nines'=>false,'redeal_talon_nines'=>true,'bot_delay'=>0)
    h = NativeRoomHarness.new(game:game,users:names,options:options,clock:clock); h.start
    ctx = GameRoomGames::ActionContext.new(random_source:GameRoomRandom::SeededSource.new(16),table_owner:names.first)
    act = ->(who,selection){
      clock.advance(1);ctx.now=clock.now;size=h.events(who).size
      raise 'Missing legal move' unless selection
      h.submit(who,selection,context:ctx)
      raise 'Move was rejected' unless h.replay(who).accepted_events.size==size+1
    }
    second_seed = contested ? 22_341 : three ? (weak ? 32 : 2879) : (weak ? 98 : 403)
    [[three ? 2 : 1,'Alice',160],[second_seed,'Bob',weak ? 100 : 120]].each_with_index do |(seed,bidder,contract),idx|
      clock.advance(6);h.view('Alice').next_random_values=[('%032x'%seed)].pack('H*').bytes.map{|b|b+1}
      act.call('Alice',game.automatic_action(h.replay('Alice'),'Alice',context:ctx))
      while (r=h.replay(bidder)).state[:phase]==:bidding
        who=r.current_player;legal=game.legal_actions(h.replay(who),who)
        bid=who==bidder ? contract : legal.any?{|a|a['bid']=='pass'} ? 'pass' : 100
        act.call(who,legal.find{|a|a['bid'].to_s==bid.to_s})
      end
      unless three
        act.call(bidder,game.legal_actions(h.replay(bidder),bidder).find{|a|a['answer']=='0'})
      end
      act.call(bidder,game.legal_actions(h.replay(bidder),bidder).find{|a|a['action']=='surrender'}) if idx.zero?
    end
    [h,ctx,act]
  end
end
