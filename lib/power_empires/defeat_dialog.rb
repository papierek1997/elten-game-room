# frozen_string_literal: true
require_relative 'result_readout'
module GameRoomPowerEmpires
  class DefeatDialog
    using GameRoomLocalization::Translations
    def self.show(program:,progress:,parent:,text:,announce:,cause_first:false)
      readout=ResultReadout.new(_('Defeat'),text:text,announce:announce,spoken_text:(text if cause_first))
      watch=Button.new(_('Watch the battle'))
      back=Button.new(_('Return to the table'))
      form=GameRoomUI::Form.new([readout,watch,back],program:program,quiet:true)
      form.accept_button=watch
      form.cancel_button=back
      choice=:table
      watch.on(:press) { choice=:watch; form.resume }
      back.on(:press) { form.resume }
      progress&.attach(form)
      yield form if block_given?
      form.wait
      choice
    ensure
      progress&.attach(parent) if parent
    end
  end
end
