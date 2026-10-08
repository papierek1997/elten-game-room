require_relative '../../support/ui'
require_relative '../../support/deathmatch_client'

module EltenAPI::UI
  def loop_update; :host; end
end
class DeathmatchOtherScene
  include EltenAPI::UI
end

def assert(value, message); raise message unless value; end

$mainthread = $currentthread = Thread.current
scene = DeathmatchOtherScene.new
h = DeathmatchClientTest::Harness.new(viewers: ['Alice'], native: true)
begin
  h.advance(50)
  host = h.clients.fetch('Alice')
  progress = host.instance_variable_get(:@progress)
  timer = progress.timer
  form = h.forms.fetch('Alice')
  h.surfaces['Alice'].controls[:forward] = 1
  h.surfaces['Alice'].controls[:fire] = true
  position = host.engine.players[0].y
  ammo = host.engine.players[0].ammo
  steps = host.engine.steps.length
  $lastactivecontrols = [Object.new]
  h.now += 0.02
  scene.send(:loop_update)
  timer.update
  assert(host.engine.steps.length == steps + 1, 'Menu and native timer advanced the engine twice')
  assert(host.engine.players[0].y == position && host.engine.players[0].ammo == ammo, 'Covered form consumed held movement or fire')
  assert(!host.paused && h.channels['Alice'].connected?, 'Covering the game paused synchronization')
  assert(h.surfaces['Alice'].controls[:forward] == 0, 'Covered keys were retained for later playback')

  host.detach_view
  assert(!form.timers.include?(timer), 'Detached form retained the progress timer')
  steps = host.engine.steps.length
  h.now += 0.02
  scene.send(:loop_update)
  assert(host.engine.steps.length == steps + 1, 'Detaching the surface stopped realtime physics')
  host.attach_view(form, h.surfaces['Alice'])
  assert(progress.timer.equal?(timer) && form.timers.count(timer) == 1, 'Reattaching created a second clock or retained a stopped timer')

  steps = host.engine.steps.length
  Thread.new do
    $currentthread = Thread.current
    h.now += 0.02
    scene.send(:loop_update)
  ensure
    $currentthread = $mainthread
  end.value
  assert(host.engine.steps.length == steps + 1, 'Another active UI scene did not advance Deathmatch')

  $lastactivecontrols = [form]
  h.now += 0.02
  steps = host.engine.steps.length
  scene.send(:loop_update)
  assert(host.engine.steps.length == steps, 'Background bridge advanced the visible form')
  timer.update
  assert(host.engine.steps.length == steps + 1, 'Returned form failed to resume its native timer')
  h.surfaces['Alice'].controls[:forward] = 1
  h.now += 0.02
  timer.update
  assert(host.engine.players[0].y > position, 'Fresh movement after returning was lost')

  h.replay.finished = true
  h.refresh
  steps = host.engine.steps.length
  ticks = h.audios['Alice'].ticks
  h.now += 0.02
  scene.send(:loop_update)
  assert(host.engine.steps.length == steps && h.audios['Alice'].ticks > ticks, 'Finished match advanced physics or stopped its sound tail')
  h.close
  ticks = h.audios['Alice'].ticks
  h.now += 0.02
  scene.send(:loop_update)
  timer.update
  assert(progress.closed? && h.audios['Alice'].ticks == ticks, 'Closed Deathmatch retained a background callback')
  assert(h.native_bus.endpoints.values.all?(&:closed?), 'Closing Deathmatch leaked its native transport')
  puts 'PASS Deathmatch Progress: one native clock, menu/other-scene neutralization, detached and visible resume, finished sound tail and close cleanup'
ensure
  h.close
  $lastactivecontrols = nil
end
