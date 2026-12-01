require_relative 'table_voice_protocol'

# Local identities survive a cleared invitation and the table form's lifetime.
# Never infer ownership from a channel number alone or disconnect another call.
class GameRoomTableVoiceMembership
  JOIN_UPDATE_SECONDS = 30
  def initialize(conference:, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }, user: -> { Session.name.to_s })
    @conference, @clock, @user, @tables = conference, clock, user, {}
  end
  def remember(table)
    voice=retain(table, :accepted)
    return unless voice
    @departing = @joining = @warning = nil # A new successful join supersedes the old one.
    unless GameRoomTableVoice.connected?(voice,@conference)
      @joining = {id:table['__id'],voice:voice,user:@user.call.to_s.dup,expires:@clock.call+JOIN_UPDATE_SECONDS}
    end
  end
  def observe(table)
    retain(table, :observed) if GameRoomTableVoice.connected?(table['voice'],@conference)
  end
  def context(table)
    voice=connected_voice(table)
    voice && !voice.equal?(table['voice']) ? table.merge('voice'=>voice) : table
  end
  def connected?(table)
    !connected_voice(table).nil?
  end
  def connected_or_joining?(table)
    connected?(table) || !!pending_join(table)
  end
  def depart(table, disconnect: true)
    observe(table) # Keep the exact identity if native leave must be retried.
    if disconnect
      if connected?(table)
        return false unless @conference.leave
      elsif (attempt=pending_join(table))
        @departing=attempt
      end
    end
    @joining=nil if @joining && @joining[:id]==table['__id']
    @tables.delete(table['__id'])
    true
  end

  # Checked by the existing extension tick only after a confirmed table exit.
  # Channel reads are local. Only the scheduled worker performs the native leave.
  def departure_due?
    attempt=@departing
    return false unless attempt
    if !same_account?(attempt) || !@conference.opened?
      @departing=nil
    elsif @clock.call>=attempt[:expires]
      @warning=attempt[:user]
      @departing=nil
    elsif GameRoomTableVoice.connected?(attempt[:voice],@conference)
      return true
    elsif @conference.channel&.id.to_i.positive?
      @departing=nil # The user is in some other conference.
    end
    false
  end
  def finish_departure
    attempt=@departing
    return unless attempt && departure_due? && @departing.equal?(attempt)
    @departing=nil
    @warning=attempt[:user] unless @conference.leave
  end
  def take_departure_warning
    return unless @warning
    user,@warning=@warning,nil
    user && user.casecmp?(@user.call.to_s)
  end
  private
  def pending_join(table)
    a=@joining
    a if a && a[:id]==table['__id'] && same_account?(a) && @clock.call<a[:expires] &&
      @conference.opened? && !@conference.channel&.id.to_i.positive?
  end
  def same_account?(attempt)
    attempt[:user].casecmp?(@user.call.to_s)
  end
  def connected_voice(table)
    current=table['voice']
    voice=current if GameRoomTableVoice.connected?(current,@conference)
    if !voice && (saved=@tables[table['__id']])
      voice=saved[:accepted] if GameRoomTableVoice.connected?(saved[:accepted],@conference)
      voice||=saved[:observed] if GameRoomTableVoice.connected?(saved[:observed],@conference)
    end
    @joining=nil if voice && @joining && @joining[:id]==table['__id'] && @joining[:voice]==voice
    voice
  end
  def retain(table, key)
    id,voice=table.values_at('__id','voice')
    return unless id && GameRoomTableVoice.valid?(voice) && voice['status']=='ready'
    saved=(@tables[id] ||= {})
    saved[key]=voice.dup.freeze unless saved[key]==voice
    @tables.shift while @tables.size>16
    saved[key]
  end
end
