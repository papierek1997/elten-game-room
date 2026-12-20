require_relative '../../support/duck_challenge_native'
require_relative '../../support/krowa'
require_relative '../../support/localization'

class KrowaNoticeDriver < DuckChallengeNativeDriver
  attr_reader :opened

  def expect_dialog(expected: nil, dismiss: :button)
    @expected, @opened, @step, @dismiss = expected, 0, nil, dismiss
  end

  def tick(form)
    return snapshot([], []) unless form.instance_variable_get(:@wait)
    raise 'Unexpected Word Tower notice' unless @expected

    text, close = form.fields
    case @step
    when nil
      @opened += 1
      @step = :close
      assert(form.fields.size == 2 && text.is_a?(EditBox) && form.index.zero?, 'The notice must start in the text field')
      flags = EditBox::Flags::ReadOnly | EditBox::Flags::MultiLine
      assert(text.flags.to_i.allbits?(flags),
        'The notice must be a read-only multiline field')
      assert(text.text.gsub(/\r\n?/, "\n") == @expected, 'The Polish notice differs from the requested text')
      assert(close.is_a?(Button) && close.label == 'Zamknij', 'The notice has no Close button')
      if @dismiss == :switch_account
        Session.name = 'Carol'
        return snapshot([], [])
      end
      return snapshot(tap(27), []) if @dismiss == :escape
      snapshot(tap(9), [])
    when :close
      @step = :done
      assert(form.fields[form.index].equal?(close), 'Tab did not reach Close')
      snapshot(tap(13), [])
    else
      raise 'Close did not dismiss the notice'
    end
  end
end

notice = "Przy tworzeniu stołu możesz teraz wybrać grę solo lub zespołową w Wieży Słów. W obu trybach liczba prób zależy od długości słowa. W grze solo możesz opublikować nowy rekord także przy zapisywaniu niedokończonej partii. Szczegóły znajdziesz w zasadach Krowy."
GameRoomTestLocalization.use_language('pl')
driver = KrowaNoticeDriver.new
run = KrowaTestGame.new(variant: 'tower', players: %w[Alice Bob])

Session.name = 'Alice'
driver.expect_dialog
race = KrowaTestGame.new(variant: 'race', scoring: 'time', players: %w[Alice Bob], program: run.program)
race.automatic
timed = race.game.build_client(run.program)
assert(timed.start && race.replay.state[:phase] == :active, 'Cannot start timed Race')
timed.after_events(race.replay, 'Alice', context: race.context)
timed.close

alice = run.game.build_client(run.program)
assert(alice.start, 'Cannot start Alice’s Krowa client')
driver.expect_dialog
alice.after_events(run.replay, 'Alice', context: run.context)
run.automatic
driver.expect_dialog(expected: notice)
alice.after_events(run.replay, 'Alice', context: run.context)
assert(driver.opened == 1, 'Starting active play did not open the notice once')
driver.expect_dialog
alice.after_events(run.replay, 'Alice', context: run.context)
alice.close

Session.name = 'ALICE'
reopened = run.game.build_client(run.program)
assert(reopened.start, 'Cannot reopen Alice’s Krowa client')
reopened.after_events(run.replay, 'ALICE', context: run.context)
reopened.close

Session.name = 'Carol'
observer = run.game.build_client(run.program)
assert(observer.start, 'Cannot start an observer’s Krowa client')
observer.after_events(run.replay, 'Carol', context: run.context)
observer.close

Session.name = 'Bob'
interrupted = run.game.build_client(run.program)
assert(interrupted.start, 'Cannot start the interrupted Krowa client')
driver.expect_dialog(expected: notice, dismiss: :switch_account)
writes = run.program.writes
interrupted.after_events(run.replay, 'Bob', context: run.context)
assert(driver.opened == 1 && run.program.writes == writes, 'A change of account acknowledged the notice')
interrupted.close

Session.name = 'Bob'
bob = run.game.build_client(run.program)
assert(bob.start, 'Cannot start Bob’s Krowa client')
driver.expect_dialog(expected: notice, dismiss: :escape)
bob.after_events(run.replay, 'Bob', context: run.context)
assert(driver.opened == 1, 'A different account missed the notice')
bob.close
driver.expect_dialog
reopened = run.game.build_client(run.program)
assert(reopened.start, 'Cannot reopen Bob’s Krowa client')
reopened.after_events(run.replay, 'Bob', context: run.context)
reopened.close
puts 'PASS Krowa first-play notice: Close, Escape, account switch, no observer or Race dialog'
