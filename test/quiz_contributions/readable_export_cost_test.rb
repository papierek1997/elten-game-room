require_relative '../support/quiz_contributions'
include QuestionContributionTest

draft = QuestionContributionTest.sample
base = draft['items'].first
draft['items'] = Array.new(80) { |i| base.merge('prompt' => "Żółw #{i + 1}?", 'source' => i.zero? ? 'Atlas' : '') }
packet = GameRoomQuizContributions::Model.packet(draft, author: 'guest')
delivery = GameRoomQuizContributions::Delivery.new(Object.new, messages: Object.new)
copied = 0
trace = TracePoint.new(:c_call) do |ev|
  copied += ev.self.size if ev.method_id == :+ && ev.self.is_a?(Array) && ev.path.end_with?('quiz_contributions/delivery.rb')
end
text = trace.enable { delivery.readable(packet) }
lines = text.split("\r\n")
first = lines.index('1')
last = lines.index('80')
assert(first && last && first < last && lines[first + 1] == 'Żółw 1?' && lines[last + 1] == 'Żółw 80?', 'Export lost question order')
assert(lines[last + 2, 6] == ['A. Dąb', 'B. Buk', 'C. Sosna', 'D. Klon', 'Correct answer: C', 'Category: Przyroda'], 'Export changed the answer key or category')
assert(lines.count('Source: Atlas') == 1 && text.end_with?("\r\n"), 'Optional source or line endings changed')
assert(copied <= draft['items'].size * 10, "Export copied #{copied} accumulated lines")
puts 'PASS readable export preserves player content without repeatedly copying the previous questions'
