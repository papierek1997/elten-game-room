require_relative '../../support/tysiac_talon_match'

[false,true].product([false,true]).each do |three,weak|
  table,ctx,play=TysiacTalonMatch.position(three:three,weak:weak)
  g=table.game;r=table.replay('Bob')
  decision=->(rep,legal){g.bot_strategy.choose(actions:legal,actor:'Bob',game:g,replay:rep,context:ctx,random_source:GameRoomRandom::SeededSource.new(23))}
  legal=g.legal_actions(r,'Bob')
  raise unless legal.any?{|a|a['reason']=='talon_nines'} && r.state[:scores]['Bob']==80
  first=decision.call(r,legal)
  play.call('Bob',first)
  if weak
    raise 'A weak hand kept the unusable talon' unless first['action']=='redeal' && table.replay('Bob').state[:phase]==:redeal
    next
  end
  raise 'A secured match was surrendered or redealt' unless first['kind']=='card' && first['card'].start_with?('9')
  60.times do
    r=table.replay('Bob')
    break if r.finished?
    who=r.current_player
    legal=g.legal_actions(table.replay(who),who)
    play.call(who,who=='Bob' ? decision.call(r,legal) : legal.first)
  end
  raise 'Playing the guaranteed contract failed to win the match' unless table.replay('Bob').winner=='Bob' && table.replay('Bob').state[:scores]['Bob']==200
end
table,ctx,=TysiacTalonMatch.position(three:false,contested:true)
r=table.replay('Bob');g=table.game
action=g.bot_strategy.choose(actions:g.legal_actions(r,'Bob'),actor:'Bob',game:g,replay:r,context:ctx,random_source:GameRoomRandom::SeededSource.new(23))
raise 'Making 200 does not win against an opponent who can make 215' unless action['action']=='redeal'
puts 'PASS two- and three-seat talons: keep a secured match, redeal weak or contested hands'
