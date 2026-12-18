require_relative '../../support/duck_challenge_native'
require_relative '../../support/krowa'
require_relative '../../support/localization'

class KrowaNoticeDriver < DuckChallengeNativeDriver
  attr_reader :opened

  def expect_dialog(expected: nil)
    @expected, @opened, @step = expected, 0, nil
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

notice = "Uwaga! Dostępny jest nowy tryb. Od teraz w wierzę słów można grać również w pojedynkę. Balans limitu prób w stosunku do liczby liter w słowach również przeszedł gruntowny lifting i jest taki sam zarówno podczas gry samodzielnej, jak i w zespole. Ranking w wierzy solo skrywa kilka niespodzianek nadających temu trybowi dynamiki. Więcej informacji znajduje się w pomocy do krowy, a odpowiednie wyjaśnienie jest dostępne podczas gry.\nZa wycyrklowanie nowych limitów, a także za stworzenie całej koncepcji solowej wierzy słów dziękujemy Petermanowi. Miłej zabawy!"
GameRoomTestLocalization.use_language('pl')
driver = KrowaNoticeDriver.new
run = KrowaTestGame.new(variant: 'tower', players: %w[Alice Bob])

Session.name = 'Alice'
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
bob = run.game.build_client(run.program)
assert(bob.start, 'Cannot start Bob’s Krowa client')
driver.expect_dialog(expected: notice)
bob.after_events(run.replay, 'Bob', context: run.context)
assert(driver.opened == 1, 'A different account missed the notice')
bob.close
puts 'PASS Krowa native first-play notice: read-only text, Tab and Close, one per local account, no observer dialog'
