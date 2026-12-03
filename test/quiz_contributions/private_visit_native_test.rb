require_relative '../support/quiz_creator_native'
require_relative '../support/quiz_contributions'

NativeOptionTest.language='en'
q=GameRoomQuizContributions
program=EltenGameRoom.allocate
draft=QuestionContributionTest.sample
%i[valid expired_before_save idle].each do |mode|
  Session.name, Session.token='guest','first'
  Dir.mktmpdir('quiz-account-view') do |dir|
    local=q::Drafts.new(QuestionContributionTest::Storage.new(dir),user:'guest',current_user:-> {Session.name})
    src=local.save(draft)
    files=QuestionContributionTest::Files.new
    repo=q::Repository.new(app_uuid:'test',user:'guest',current_user:-> {Session.name},client:Object.new,api:files)
    box=QuestionContributionTest::Mailbox.new
    ui=q::Controller.new(program,drafts:local,repository:repo,delivery:q::Delivery.new(repo,messages:box))
    stage=0
    Form.driver=lambda do |form|
      stage+=1
      case stage
      when 1
        raise 'Missing private set' unless form.fields.first.header==draft['title']
        form.fields.first.index=1
        form.accept_button.press
      when 2
        raise 'Missing private question' unless form.fields.first.options.first.include?(draft['items'][0]['prompt'])
        form.accept_button.press
      when 3
        raise 'Not the real editor' unless form.fields.first.is_a?(EditBox)
        if mode==:idle
          form.instance_variable_set(:@wait,true); Session.name='other'; form.update
          raise 'Idle private form did not close' if form.instance_variable_get(:@wait)
        else
          form.fields.first.set_text('Changed question?')
          Session.token='second' if mode==:expired_before_save
          form.fields.grep(Button).find { |b| b.label=='Save' }.press
        end
      else
        raise 'Expired visit reopened another form' unless mode==:valid && stage<=5
        form.cancel_button.press
      end
    end
    ui.edit(src)
    Session.name, Session.token='guest','first'
    if mode==:valid
      raise 'The edited text was not saved' unless repo.read(repo.list.fetch(0))['items'][0]['prompt']=='Changed question?' && local.list.empty?
    else
      raise 'A stale edit was written' unless files.rows.empty? && local.list.fetch(0)['items'][0]['prompt']==src['items'][0]['prompt']
    end
    raise 'The editor sent a proposal' unless box.rows.empty?
  end
end
puts 'PASS private editor visit: ordinary save, relogin before Save and loss of idle form'
