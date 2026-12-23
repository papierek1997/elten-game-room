# frozen_string_literal: true
require_relative '../../support/power_empires_player'
include GameRoomTest::Assertions
assert_equal(12,GameRoomPowerEmpires::Campaign::STAGES.size)
assert_raises(ArgumentError) { GameRoomPowerEmpires::Campaign.open(-1) }
((0..11).to_a+[:outpost]).each do |i|
  next if ENV['POWER_EMPIRES_CHAPTER'] && i.to_s!=ENV['POWER_EMPIRES_CHAPTER']
  m=GameRoomPowerEmpires::Campaign.open(i,seed:47)
  p=PowerEmpiresPlayer.new(m.world)
  case i
  when 0 then p.frontier
  when 1
    mine,home=%w[A1 B1].map { |sq| p.square(sq) }
    p.order(:build,p.ids(:worker),[:barracks,mine])
    trained=false; previous=nil
    250.times do |j|
      break if p.world.outcome
      if !trained && (b=p.ids(:barracks).first)
        p.ids(:worker).each { |id| p.order(:work,id,[mine,0]) }
        p.order(:train,b,:infantry); p.order(:rally,b,home); trained=true
      end
      # Respond to the scouts and each visible attack, rather than watching
      # the mine while the second column destroys the undefended settlement.
      targets=p.seat.visible_sectors.flat_map { |sq| p.seat.objects(sq).filter_map { |row| [sq,row[3],row[1]] if row[0]==0 && !p.seat.allied?(row[2]) } }
      dest=targets.min_by { |sq,_,_| p.world.map.distance(home,sq) }
      army=p.ids(:infantry)+p.ids(:archer)
      dest||= j*24>3800 ? p.square(%w[A3 A5 B5 C5 C3][(j*24/180)%5]) : home
      if previous!=dest && !army.empty?
        p.order(dest.is_a?(Array) ? :focus_fire : :advance,army,dest); previous=dest
      end
      p.ticks(24)
    end
  when 2
    p.ids(:priest).each { |u| p.spell(:exorcism,u,'B1') }
    p.ticks(100); p.go(p.ids(:priest),'C1')
  when 3
    p.ticks(1); assert(p.ids(:rider).empty?)
    p.go(p.ids(:priest),'B1')
    p.until_true { p.rows(:priest).all? { |r| r[2]==p.square('B1') && r[5].nil? } }
    p.ids(:priest).first(3).each { |u| p.spell(:resurrection,u,'B1') }
    assert_equal(18,p.ids(:rider).size)
    p.order(:advance,p.ids(:rider).first(10),p.square('C1'))
    p.order(:move,p.ids(:rider).last(8),p.square('D1'))
    p.order(:modified,p.ids(:priest),[:move,p.square('D1'),2])
  when 4
    priest=p.ids(:priest).first
    assert_equal(:route,p.seat.order(:move,[priest],p.square('B1')))
    p.until_true { p.seat.survey(p.square('A1')).fetch(:counts).keys.any? { |_,k| k==:air_transport } }
    p.spell(:conversion,priest,'A1'); p.until_true { !p.ids(:air_transport).empty? }
    plane=p.ids(:air_transport).first
    p.order(:embark,priest,plane); p.until_true { p.rows(:priest).first[5]==[:aboard,plane] }
    p.go(plane,'D1'); p.order(:unload,plane,p.square('D1'))
    p.ticks(420) # Let the priest recover enough mana for a second conversion.
    p.spell(:conversion,priest,'E1'); p.until_true { !p.ids(:boat).empty? }
    ship=p.ids(:boat).first
    p.order(:embark,priest,ship); p.until_true { p.rows(:priest).first[5]==[:aboard,ship] }
    p.go(ship,'F1')
  when 5
    p.spell(:vision,p.ids(:priest).first,'B1')
    p.go(p.ids(:priest),'B1')
    p.go(p.ids(:rider),'C1',:advance)
    p.ticks(4)
    8.times do |n|
      break if p.world.outcome
      p.spell(:vision,p.ids(:priest)[n%p.ids(:priest).size],'C1')
      p.ticks(36)
    end
  when 6
    p.order(:upgrade,p.ids(:archer).first,:dark_archer)
    p.until_true { !p.ids(:dark_archer).empty? }
    p.go(p.ids(:dark_archer),'B1',:advance)
  when 7
    caster=p.ids(:necromancer).first
    %w[B1 C1 D1 E1].each do |place|
      break if p.world.outcome
      if place=='E1'
        # Revisit the cleared battlefield and actually reach each centre.
        # Raise the remaining fallen soldiers before committing to a siege;
        # reduced arrow damage makes the melee component essential.
        %w[C1 B1 D1].each do |cleared|
          p.order(:position,caster,[p.square(cleared),GameRoomPowerEmpires::Terrain::CENTER])
          p.until_true { p.rows(:necromancer).first[5].nil? }
          3.times { p.seat.order(:cast,[caster],[:raise_dead,p.square(cleared)]); p.ticks(4) }
        end
        regroup=p.ids(:archer)+p.ids(:infantry)+p.ids(:skeleton)+p.ids(:zombie)
        p.order(:move,regroup,p.square('D1'))
        p.until_true { regroup.all? { |id| p.seat.roster.find { |r| r[0]==id }&.[](2)==p.square('D1') } }
      end
      army=p.ids(:infantry)+p.ids(:archer)+p.ids(:zombie)+p.ids(:skeleton)
      p.order(:advance,army,p.square(place)) unless army.empty?
      p.ticks(20) # Keep the valuable caster behind the first wave.
      p.order(:move,caster,p.square(place)) if !p.world.outcome && p.ids(:necromancer).include?(caster)
      24.times do
        p.ticks(4); break if p.world.outcome
        current=p.rows(:necromancer).first
        p.seat.order(:cast,[caster],[:raise_dead,current[2]]) if current
        if place=='E1'
          # Concentrate the assembled army on one tower before the next.
          tower=p.seat.objects(p.square(place)).select { |r| r[0]==0 && r[3]==:guard }.min_by { |r| [r[4].div(101),r[1]] }
          fighters=p.ids(:archer)+p.ids(:infantry)+p.ids(:skeleton)+p.ids(:zombie)+p.ids(:necromancer)
          p.order(:focus_fire,fighters,[p.square(place),:guard,tower[1]]) if tower && !fighters.empty?
        end
      end
    end
  when 8
    p.ticks(24); assert_equal(6,p.ids(:necromancer).size,'The archers in B1 must not wipe out the starting army from A1')
    caster=p.ids(:necromancer)
    caster.each { |u| p.spell(:blight,u,'B1') }; p.ticks(92)
    p.order(:move,caster,p.square('B1'))
    p.ticks(585) # Raise the first wave only once the next volley is available.
    caster.first(4).each { |u| p.spell(:blight,u,'C1') }; p.ticks(80)
    caster.each { |u| p.seat.order(:cast,[u],[:raise_dead,p.square('B1')]) }
    army=-> { p.ids(:zombie)+p.ids(:skeleton) }
    p.order(:advance,army.call,p.square('C1')); p.ticks(24)
    p.order(:move,caster,p.square('C1'))
    80.times do |j|
      p.ticks(12); break if p.world.outcome
      p.rows(:necromancer).each { |id,_,at,*_| p.seat.order(:cast,[id],[:raise_dead,at]) }
      next unless j>6
      p.order(:advance,p.ids(:necromancer),p.square('D1')) if j==10
      army.call.each_slice(64) { |group| p.order(:advance,group,p.square('D1')) } if j%3==0
      # The priests of the dead stay behind the wave and raise replacements.
    end
  when 9
    assert_equal(:route,p.seat.order(:move,p.ids(:infantry),p.square('B1')))
    p.spell(:recall,p.ids(:mage).first,'A1')
    recalled=-> { p.rows(:infantry).select { |r| r[2]==p.square('B1') } }
    assert_equal(36,recalled.call.size)
    assert_equal(36,recalled.call.map { |r| p.seat.owned_point(r[0]) }.uniq.size,'Recall must leave a distinct place for every soldier')
    p.order(:advance,recalled.call.map(&:first),p.square('C1'))
    p.ticks(400)
    unless p.world.outcome
      p.spell(:recall,p.ids(:mage).first,'A1')
      p.order(:advance,recalled.call.map(&:first),p.square('C1'))
    end
  when 10
    # The raiders don't blindly ride past exposed artillery on their way
    # to A1. Clear their staging area, then attack the towers together.
    p.go(p.ids(:rider)+p.ids(:catapult),'C3',:advance)
    c3=p.square('C3')
    p.until_true { p.rows(:rider).any? { |r| r[2]==c3 } &&
      p.seat.survey(c3)[:counts].keys.none? { |side,k| !p.seat.allied?(side) && k==:rider } }
    p.order(:advance,p.ids(:catapult)+p.ids(:rider),p.square('J1'))
  when 11
    worker=p.ids(:worker)
    assert_equal(:route,p.seat.order(:move,worker,p.square('B1')))
    p.order(:work,worker,[p.square('A1'),1]); p.until_true { p.world.map.next_step(p.square('A1'),p.square('B1'),:land,0) }
    p.go(worker,'B1')
  when :outpost
    a=p.ids(:worker).first
    p.order(:train,p.ids(:hall).first,:worker)
    p.order(:work,a,[p.square('A1'),0])
    p.until_true { p.ids(:worker).size>=2 }
    p.order(:stop_training,p.ids(:hall).first)
    p.order(:work,p.ids(:worker)[1],[p.square('A1'),0])
    p.until_true { p.seat.summary[:gold]>=7 }
    p.build(:barracks,a,'B1')
    p.order(:work,a,[p.square('A1'),0]); p.order(:train,p.ids(:barracks).first,:infantry)
    p.order(:move,p.ids(:infantry),p.square('B1')); p.order(:rally,p.ids(:barracks).first,p.square('B1'))
    p.until_true { p.ids(:infantry).size>=4 }
    p.go(p.ids(:infantry),'C3',:advance)
    # The orc commander may have built away from its first base. Locate
    # the remaining forts using the same visible information as the player.
    explored={}
    40.times do
      break if p.world.outcome
      targets=p.seat.visible_sectors.flat_map { |s| p.seat.survey(s).fetch(:counts).keys.filter_map { |owner,k|
        [s,k] if !p.seat.allied?(owner) && GameRoomPowerEmpires::World::BUILDINGS.key?(k) } }
      current=p.rows(:infantry).first.fetch(2)
      explored[current]=p.world.tick
      if (target=targets.first)
        p.order(:focus_fire,p.ids(:infantry),target)
        p.order(:rally,p.ids(:barracks),target.first)
      else
        # The last peon may have fled. Scout the least recently occupied
        # accessible square, without reading the opponent's private roster.
        steps=p.seat.visible_sectors.flat_map { |s| p.seat.survey(s).fetch(:exits).filter_map { |to,_,open| to if open } }.uniq
        goal=steps.reject { |s| s==current }.min_by { |s| [explored.fetch(s,-1),s] }
        p.order(:advance,p.ids(:infantry),goal) if goal
      end
      p.ticks(80)
    end
  end
  p.win
  puts "#{m.stage.name}: #{p.world.tick} ticks, victory by player orders."
end
