require_relative '../support/quiz_contributions'
include QuestionContributionTest
Q = GameRoomQuizContributions

[false, true].product([false, true]).each do |based, committed|
  files = QuestionContributionTest::Files.new
  repo = Q::Repository.new(app_uuid:'test', user:'guest', current_user:-> { 'guest' }, client:Object.new, api:files)
  source = sample
  source = repo.save(source.merge('snapshot'=>SecureRandom.uuid)) if based
  sibling = repo.save(Q::Model.draft(source).merge('title'=>'Another edit', 'snapshot'=>SecureRandom.uuid))
  unrelated = repo.save(sample.merge('snapshot'=>SecureRandom.uuid))
  local = source.merge('title'=>'Selected edit', 'snapshot'=>SecureRandom.uuid)
  files.fail = [:upload, committed]
  rejects(IOError) { repo.save(local) }
  assert(repo.delete(local), 'A selected pending draft could not be removed')
  assert(repo.list.map { |r| r['resource_id'] }.sort == [sibling,unrelated].map { |r| r['resource_id'] }.sort,
    "Wrong remaining drafts after interrupted upload (base=#{based}, committed=#{committed})")
end

[false, true].each do |delete_committed|
  files = QuestionContributionTest::Files.new
  repo = Q::Repository.new(app_uuid:'test', user:'guest', current_user:-> { 'guest' }, client:Object.new, api:files)
  base = repo.save(sample.merge('snapshot'=>SecureRandom.uuid))
  local = base.merge('description'=>'Current revision', 'snapshot'=>SecureRandom.uuid)
  files.fail = [:upload, true]
  rejects(IOError) { repo.save(local) }
  later = repo.save(Q::Model.draft(local).merge('description'=>'Later edit elsewhere', 'snapshot'=>SecureRandom.uuid))
  files.fail = [:delete, delete_committed]
  rejects(IOError) { repo.delete(local) }
  2.times { assert(repo.delete(local), 'A repeated delete was not idempotent') }
  assert(repo.list.map { |r| r['resource_id'] } == [later['resource_id']], 'Retry removed a different revision')
end

# Do not remove even the old base if the namesake is a different snapshot.
files = QuestionContributionTest::Files.new
repo = Q::Repository.new(app_uuid:'test', user:'guest', current_user:-> { 'guest' }, client:Object.new, api:files)
base = repo.save(sample.merge('snapshot'=>SecureRandom.uuid))
local = base.merge('description'=>'Unsynced', 'snapshot'=>SecureRandom.uuid)
different = repo.save(Q::Model.draft(local).merge('description'=>'Different contents', 'snapshot'=>local['snapshot']))
rejects { repo.delete(local) }
assert(repo.list.map { |r| r['resource_id'] }.sort == [base,different].map { |r| r['resource_id'] }.sort,
  'A filename collision deleted data before verifying the contents')
puts 'PASS draft cleanup distinguishes uncertain uploads, previous revisions, sibling edits and namesakes'
