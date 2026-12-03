require_relative '../support/quiz_creator_native'
require_relative '../support/private_archives'

# The resource service is isolated. The application opens its real selectable
# forms, builds its normal archive adapter, and consumes actual manifests.
Session.name, Session.token = 'Alice', 'first'
NativeOptionTest.language='en'
app = EltenGameRoom.allocate
app.define_singleton_method(:background_music) { nil }
stores = {}
app.define_singleton_method(:build_saved_games) do |owner, valid|
  AccountSavedGames.new(self, owner: owner, valid: valid, resources: stores.fetch(owner.downcase))
end
%w[Alice Bob].each do |owner|
  Session.name = owner
  files = PrivateArchiveDouble.new
  upload = files.method(:upload)
  files.define_singleton_method(:upload) { |*a, **k| upload.call(*a, **k).tap { |r| r.uploader=owner } }
  stores[owner.downcase] = files
  row = {'id'=>SecureRandom.uuid, 'owner'=>owner, 'game'=>'uno', 'saved_at'=>123,
    'players'=>[owner, owner+'-partner'], 'events'=>[]}
  writer=app.send(:saved_games)
  row['checksum']=writer.send(:checksum,row)
  writer.persist(row)
end
app.define_singleton_method(:alert) { |text| raise "Unexpected notice: #{text}" }
mode=nil
jobs=[]
app.define_singleton_method(:run_network_task) do |title, **_, &work|
  jobs << [title,Session.name]
  result=Thread.new(&work).value
  Session.token='second' if mode==:new_login
  result
end
app.define_singleton_method(:confirm) { |_| Session.name='Bob'; true }
[:ordinary,:new_login,:delete,:fresh].each do |visit|
  Session.name, Session.token = visit==:fresh ? 'Bob' : 'Alice', 'first'
  mode=visit; forms=0; jobs.clear
  Form.driver=lambda do |form|
    forms+=1
    fields=form.fields.first
    raise 'Revoked login presented its list' if mode==:new_login
    if forms==1
      raise 'Wrong archive in the actual list' unless fields.options.one? && fields.options.first.include?(Session.name+'-partner')
      if mode==:delete
        form.accept_button.press
      else
        form.cancel_button.press
      end
    elsif forms==2 && mode==:delete
      fields.index=2; form.accept_button.press
    else
      raise 'Reopened stale private view'
    end
  end
  app.send(:show_resumable_games)
  raise 'Unexpected form count' unless forms=={ordinary:1,new_login:0,delete:2,fresh:1}.fetch(mode)
  raise 'Delete scheduled for a different login' unless jobs.one?
end
raise 'Changed either archive' unless stores.values.all? { |f| f.list(timeout:0).one? }
puts 'PASS saved-game native picker: fresh login, late result, confirmed action and new account'
