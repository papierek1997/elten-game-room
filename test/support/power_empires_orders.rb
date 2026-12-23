# Observe the commands accepted by the real authority while it is running.
# Bot commands intentionally leave only a digest in the handover journal.
module PowerEmpiresAcceptedOrders
  def accepted_orders; @accepted_orders ||= []; end

  def receive(sender, command)
    result = super
    accepted_orders << [world.tick, sender, JSON.parse(JSON.generate(command))] if result.last == 'ok'
    result
  end
end
