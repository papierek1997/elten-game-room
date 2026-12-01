require_relative '../../support/quiz_party_review_regressions'
require_relative '../../support/final_event_transcript'

fixture = QuizReviewFixture.new(%w[Alice Bob])
game, room = fixture.game, fixture.h
counter = Module.new do
  attr_accessor :rendered_answers
  private
  def answer_result_text(*arguments)
    @rendered_answers = @rendered_answers.to_i + 1
    super
  end
end
game.extend(counter)
prior = final = nil
400.times do
  view = room.replay('Alice')
  if view.finished?
    final = view
    break
  end
  state, prior = view.state, view
  action = nil
  if state[:phase] == :answering && (who = view.players.find { |player| !state[:commitments].key?(player) })
    index = game.send(:correct_option_index, state)
    index = (index + 1) % 4 if who == 'Bob' && state[:round] > 5
    action = {'kind'=>'question', 'action'=>'submit', 'question_id'=>game.surface_spec(view, who).id, 'answer'=>index.to_s}
  elsif state[:phase] == :choosing
    who = view.current_player
    action = {'kind'=>'question', 'action'=>'submit', 'question_id'=>game.send(:category_surface_id, state), 'answer'=>state[:choices].first}
  else
    who = view.players.find { |player| game.automatic_action(view, player, context: fixture.contexts.fetch(player)) }
    unless who
      fixture.advance(fixture.contexts.fetch('Alice').now + 1)
      next
    end
  end
  room.submit(who, action, context: fixture.contexts.fetch(who), replay: view)
end
raise 'Quiz fixture did not legally settle the tied fifth round followed by a sixth' unless final &&
  final.history.count { |line| line.kind == :tie_round } == 1 && game.participant_scores(final) == {'Alice'=>18, 'Bob'=>15}
room.assert_converged('six-round Quiz with tie-break')
repository = room.repositories.fetch('Alice')
session = repository.snapshot_for(room.session).session
%w[Alice Bob Observer].each do |viewer|
  spoken = FinalEventTranscript.read(game, repository, session, prior, final, viewer)
  victories = spoken.select { |line| line.include?('won the game') }
  raise "Unexpected victories for #{viewer}: #{victories.inspect}" unless victories == ['Alice won the game with 18 points.']
  raise 'Lost the correct answer or both answer verdicts' unless spoken.any? { |line| line.start_with?('Correct answer: ') } &&
    spoken.count { |line| line.include?('answered ') } == 2
  # Opening history must still give the entire game; one new event should
  # only format the two current verdicts, including on an observing client.
  raise 'Full answer history was truncated' unless game.history_entries_for_display(final, viewer).count { |e| e.kind == :answer_result } == 36
  game.rendered_answers = 0
  game.describe_event(final.accepted_events.last, repository, final, viewer)
  raise "Rendered #{game.rendered_answers} old/current verdicts" unless game.rendered_answers == 2
end
puts 'PASS Quiz tie-break, one final scored announcement for winner, loser and observer, event-local answer formatting'
