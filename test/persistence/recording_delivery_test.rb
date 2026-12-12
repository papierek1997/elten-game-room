require_relative '../support/ui'
require_relative '../support/recordings'
require_relative '../../lib/recordings/delivery'
include RecordingTest
R=GameRoomRecordings

module EltenLink
  class Error < StandardError
    attr_reader :code,:response
    def initialize(code,response)
      @code,@response=code,response
      super(code)
    end
  end
end

class RecordingMailbox
  Message=Struct.new(:id,:sender,:receiver,:subject,:text,:attachments,:attachments_names,:date,:owner,keyword_init:true)
  Page=Struct.new(:messages,:more,keyword_init:true)
  Info=Struct.new(:id,:name,:size,keyword_init:true)
  attr_reader :sent,:deleted,:rows,:files
  attr_accessor :lose_reply,:fail_upload
  def initialize(account)
    @account=account;@rows=[];@files={};@sent=0;@deleted=[];@id=0
  end
  def send_text(client,to:,subject:,text:,attachments:)
    raise IOError,'Upload failed before sending the message' if @fail_upload
    client.api_data('POST','/api/v1/messages',{})
    @sent+=1
    key="attachment#{@sent}"
    @files[key]={name:File.basename(attachments[0]),bytes:File.binread(attachments[0])}
    [@account.call,to].uniq.each do |owner|
      @id+=1
      @rows << Message.new(id:@id,sender:@account.call,receiver:to,subject:subject,text:text,
        attachments:[key],attachments_names:[@files[key][:name]],date:1_800_000_000,owner:owner)
    end
    raise IOError,'Lost message acknowledgement' if @lose_reply
    true
  end
  def messages(_client,user:,subject:,limit:)
    Page.new(messages:@rows.select { |row| row.owner==@account.call && (subject.nil? || row.subject==subject) &&
      (row.sender.casecmp?(@account.call) ? row.receiver : row.sender).casecmp?(user) }.first(limit),more:false)
  end
  def search_messages(_client,query)
    Page.new(messages:@rows.filter_map do |row|
      next unless row.owner==@account.call && row.text.include?(query)
      # On native global search an outgoing message's receiver is the empty
      # conversation key, not its recipient. A scoped conversation retains it.
      row.dup.tap { |message| message.receiver='' if row.sender.casecmp?(@account.call) }
    end,more:false)
  end
  def delete_message(_client,id)
    row=@rows.find { |item| item.owner==@account.call && item.id==id }
    raise 'Tried to delete a foreign message' unless row
    @rows.delete(row);@deleted << [row.owner,id]
    true
  end
  def info(_client,id)
    file=@files.fetch(id)
    Info.new(id:id,name:file[:name],size:file[:bytes].bytesize)
  end
  def download_url(id); "https://recordings.invalid/#{id}"; end
end

Dir.mktmpdir('pg-recording-messages-') do |temporary|
  account='Alice'
  program=RecordingTest::Program.new(temporary)
  mailbox=RecordingMailbox.new(-> {account})
  client=Object.new
  client.define_singleton_method(:api_data) { |*args,**| true }
  client.define_singleton_method(:api_download) { |path,**| mailbox.files.fetch(path.delete_prefix('/'))[:bytes] }
  alice=R::Library.new(program,account:'Alice',current_account:-> {account})
  source=alice.save_document(document)
  delivery=R::Delivery.new(alice,client:client,messages:mailbox,attachments:mailbox)
  # Sharing one item must not open even a single unrelated library entry.
  listing=alice.method(:list)
  alice.define_singleton_method(:list) { raise 'Sending a recording scanned the whole library' }
  result=delivery.send_file(source,recipient:'Bob')
  alice.define_singleton_method(:list,listing)
  assert(result=={sent:true,removed:true})
  assert(mailbox.rows.size==1 && mailbox.rows[0].owner=='Bob','Sender cleanup affected the recipient copy')
  assert(alice.list.size==1,'Sending removed the library game')
  account='Bob'
  bob=R::Library.new(program,account:'Bob',current_account:-> {account})
  received=R::Delivery.new(bob,client:client,messages:mailbox,attachments:mailbox)
  refs=received.incoming
  assert(refs.size==1)
  packet=received.receive(refs[0])
  assert(bob.list.empty? && mailbox.rows.size==1,'Preview imported or removed a message automatically')
  kept=bob.import_bytes(packet[:bytes],extension:packet[:extension])
  assert(bob.list.size==1 && R::Document.parse(bob.read(kept))['metadata']['game']=='axel_pong')
  assert(bob.import_bytes(packet[:bytes],extension:packet[:extension])==kept,'Repeated import created a duplicate recording')
  assert(mailbox.rows.size==1,'Persistent import removed a message without the separate choice')
  received.remove_received(refs[0])
  assert(mailbox.rows.empty? && bob.list.size==1)
  refuses(R::Unavailable) { received.remove_received(refs[0]) }

  account='Alice'
  other=alice.save_text(['Another match'],game_name:'Scopa',players:%w[Alice Bob])
  mailbox.lose_reply=true
  refuses(IOError) {delivery.send_file(other,recipient:'Bob')}
  assert(mailbox.sent==2)
  mailbox.lose_reply=false
  result=delivery.send_file(other,recipient:'Bob')
  assert(mailbox.sent==2 && result[:sent],'Uncertain delivery was resent instead of reconciled')
  assert(mailbox.rows.none? { |row| row.owner=='Alice' })

  upload_trial=alice.save_text(['Upload retry'],game_name:'Retry test',players:%w[Alice Bob])
  mailbox.fail_upload=true
  refuses(IOError) {delivery.send_file(upload_trial,recipient:'Bob')}
  sent_before=mailbox.sent
  mailbox.fail_upload=false
  delivery.send_file(upload_trial,recipient:'Bob')
  assert(mailbox.sent==sent_before+1,'Failure before message POST incorrectly prevented retry')

  large=alice.save_text(['x'*(R::Delivery::MAX_ATTACHMENT+100)],game_name:'Long match',players:%w[Alice Bob])
  # Windows users can add an uppercase extension manually. ZIP entries
  # must still use the canonical name verified by the receiving client.
  File.rename(File.join(alice.root,large),File.join(alice.root,'LARGE.TXT'))
  large='LARGE.TXT'
  failures=%w[messages.receiver_not_found rate_limits.exceeded]
  client.define_singleton_method(:api_data) do |*args,**|
    if (failure=failures.shift)
      raise EltenLink::Error.new(failure,{'success'=>false,'error'=>{'code'=>failure}})
    end
    true
  end
  2.times { refuses(EltenLink::Error) { delivery.send_file(large,recipient:'Bob') } }
  assert(mailbox.sent==sent_before+1,'Rejected messages must never reach the mailbox')
  delivery.send_file(large,recipient:'Bob')
  assert(mailbox.files.values.last[:name].end_with?('.txt.zip'),'Large compressible history was not packaged')
  account='Bob'
  ref=received.incoming.find { |row| row['description']=='Long match' }
  imported=received.receive(ref)
  assert(imported[:extension]=='.txt' && imported[:bytes].bytesize>R::Delivery::MAX_ATTACHMENT)
  mailbox.files[ref['attachment']][:bytes]='corrupt'
  refuses {received.receive(ref)}
  assert(mailbox.rows.any? { |row| row.id==ref['message_id'] },'Failed import deleted its source message')

  account='Alice'
  delivery.send_file(other,recipient:'Alice')
  # A still-visible sent copy addressed to someone else is not an import.
  foreign=mailbox.rows.find { |row| row.owner=='Bob' }.dup
  foreign.owner='Alice'
  mailbox.rows << foreign
  refs=delivery.incoming
  assert(refs.none? { |row| row['message_id']==foreign.id },'A sent copy addressed to Bob appeared in Alice’s imports')
  self_copy=refs.find { |row| row['description']=='Scopa' }
  assert(self_copy && self_copy['sender']=='Alice','The sole self-addressed copy was hidden from import')
  assert(delivery.receive(self_copy)[:bytes]==alice.read(other))
  delivery.remove_received(self_copy)
  assert(mailbox.rows.select { |row| row.owner=='Alice' }==[foreign] && alice.read(other))

  delayed = alice.save_text(['Delayed index'],game_name:'Queued',players:%w[Alice Carol])
  before = mailbox.sent
  list_messages = mailbox.method(:messages)
  invisible = true
  mailbox.define_singleton_method(:messages) do |*args, **keys|
    invisible ? self.class::Page.new(messages:[],more:false) : list_messages.call(*args,**keys)
  end
  first = delivery.send_file(delayed,recipient:'Carol')
  assert(first == {sent:true,removed:false}, 'An empty index was treated as successful sender cleanup')
  invisible = false
  remove = mailbox.method(:delete_message)
  lose_delete_reply = true
  mailbox.define_singleton_method(:delete_message) do |*args|
    ok = remove.call(*args)
    if lose_delete_reply
      lose_delete_reply = false
      raise IOError, 'Lost reply after removing our sent copy'
    end
    ok
  end
  assert(delivery.send_file(delayed,recipient:'Carol') == {sent:true,removed:false})
  assert(delivery.send_file(delayed,recipient:'Carol') == {sent:true,removed:true})
  assert(mailbox.sent == before+1 && mailbox.rows.count { |row| row.owner=='Carol' }==1, 'Rechecking a delayed or uncertain cleanup sent a second copy')

  %w[timeout api_error messages.receiver_not_found].each do |code|
    attempts=0
    client.define_singleton_method(:api_data) do |*args,**|
      attempts+=1
      raise EltenLink::Error.new(code,nil)
    end
    other=alice.save_text([code],game_name:'Unknown',players:%w[Alice Carol])
    refuses(EltenLink::Error) {delivery.send_file(other,recipient:'Carol')}
    refuses(R::UserMessage) {delivery.send_file(other,recipient:'Carol')}
    assert(attempts==1,'A failed POST without a definite rejection was repeated')
  end
  mailbox.define_singleton_method(:search_messages) { |*| self.class::Page.new(messages:[],more:true) }
  refuses(R::UserMessage) {delivery.incoming}
end
puts 'PASS recording messages: native-shaped attachments, exact sender cleanup, preview/import separation, optional recipient deletion, deduplication, lost acknowledgements and bounded compressed sharing'
