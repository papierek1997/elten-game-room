# frozen_string_literal: true
require_relative 'project_explorer'
require_relative 'map_catalog'
require_relative 'playfield'
require_relative 'battle'
require_relative 'soundscape'
require_relative '../game_room_ui'
require_relative 'editor_actions'
require_relative 'editor_garrison'
require_relative 'editor_claims'
require_relative 'editor_test_run'

module GameRoomPowerEmpires
  class DesignGrid < MapGrid
    attr_accessor :try_step
    def move_by(dx,dy)
      return super unless @try_step
      pos=@try_step.call(dx,dy)
      if pos
        self.x,self.y=pos
      elsif border_sound && !silent
        play_sound("border",volume:100,pitch:100,pan:lpos)
      end
    end
  end

  module DesignRouting
    def key_processed(key)
      return true if fields[index].is_a?(DesignGrid) && fields[index].owns_map_chord?(key)
      super
    end
    private
    def key_pressed?(key,**flags)
      return false if fields[index].is_a?(DesignGrid) && (key==:key_enter || key==9 && raw_key_pressed?(9))
      super
    end
  end

  class MapEditor
    include MapVocabulary
    include EditorActions
    include EditorGarrison
    include EditorClaims
    include EditorTestRun
    using GameRoomLocalization::Translations
    attr_reader :grid
    def initialize(program,account:,speed:1)
      @program,@account,@speed=program,account,speed
      @valid=GameRoomUI.login_scope(program,user:account)
      @library=ProjectLibrary.new(program,account)
    end

    def show
      index=0
      while @valid.call
        begin
          index=choose(_('Map design'),[_('New map'),_('Open project'),_('Copy a skirmish map'),_('Back')],index)
          return if index.nil? || index==3
          names=storage { @library.projects.keys.sort_by(&:downcase) }
          if index==1
            if names.empty?
              message(_('There are no saved projects.'))
              next
            end
            n=choose(_('Open project'),names)
            next unless n
            project=storage { @library.open(names[n]) }
          else
            project=index==2 ? copy_project(names) : new_project(names)
            next unless project
          end
          return unless @valid.call
          edit(project,new_file:index!=1)
        rescue MapProject::Invalid,KeyError,JSON::ParserError
          message(_('This map project is invalid.'))
        rescue Storage::Unreadable
          message(_('Map projects could not be read. The file has not been replaced.'))
        rescue IOError,SystemCallError
          message(_('Cannot read map projects.'))
        end
      end
    end

    private
    def storage(&block)
      EltenAPI::Tasks.run(title:_('Map projects'),cancellable:false,show_after:2,&block)
    end

    def choose(title,options,index=0)
      GameRoomUI.choose_index(title,options,program:@program,index:index,valid:@valid)
    end

    def message(text)
      field=GameRoomUI::HelpText.new(_('Map design'),type:EditBox::Flags::ReadOnly | EditBox::Flags::MultiLine,
        text:text,quiet:true)
      close=Button.new(_('Close'))
      form=GameRoomUI::Form.new([field,close],program:@program,quiet:true)
      form.close_unless(&@valid)
      form.accept_button=form.cancel_button=close
      close.on(:press) { form.resume }
      form.wait
    end

    # Fields use the host's type-ahead, number editing, selection and Braille.
    def ask(specs,accept=_('Apply'))
      controls=specs.map do |title,value,options|
        if options.is_a?(Array)
          ListBox.new(options,header:title,index:value,quiet:true)
        elsif options==:check
          CheckBox.new(title,checked:value)
        else
          field=EditBox.new(title,text:value.to_s,type:options ? EditBox::Flags::Numbers : 0,quiet:true)
          field.select_all unless value.to_s.empty?
          field
        end
      end
      ok,cancel=Button.new(accept),Button.new(_('Cancel'))
      form=GameRoomUI::Form.new(controls+[ok,cancel],program:@program,quiet:true)
      form.close_unless(&@valid)
      yield form,controls if block_given?
      form.accept_button,form.cancel_button=ok,cancel
      result=nil
      ok.on(:press) do
        values=[]
        error=nil
        specs.each_with_index do |(title,_,options),i|
          control=controls[i]
          v=case options
            when Array then control.index
            when :check then control.checked==true
            when Range
              n=Integer(control.text.to_s,10,exception:false)
              unless n && options.cover?(n)
                error=_('%{field}. Enter a number from %{min} to %{max}.') % {field:title,min:options.min,max:options.max}
              end
              n
            else
              name=control.text.to_s.strip
              error=_('Use a name of 1 to 80 characters.') if name.empty? || name.size>80 || name.match?(/[[:cntrl:]]/)
              name
            end
          if error
            form.index=i
            break
          end
          values<<v
        end
        if error
          speak(error)
        else
          result=values
          form.resume
        end
      end
      cancel.on(:press) { form.resume }
      form.wait
      result if @valid.call
    end

    # The form stays filled in, so only the name has to be corrected.
    def name_taken?(name,names)
      return false unless names.any? { |s| s.casecmp?(name) }
      message(_('A project with that name already exists.'))
      true
    end

    def new_project(names=[])
      mode=choose(_('New map'),[_('Skirmish'),_('Mission: reach a sector')])
      return unless mode
      types=Terrain::TYPES
      fields=[[_('Map name'),''],[_('Author'),@account],
        [_('Columns (number of sectors across)'),10,1..26],
        [_('Rows (number of sectors down)'),10,1..64],
        [_('Sector size in metres (the standard size is 12 metres)'),12,6..40],
        [_('Housing limit (maximum number of places for units per player)'),80,1..10000],
        [_('Initial terrain'),0,types.map { |k| terrain_label(k) }],
        [_('Meadows per sector'),4,0..64],[_('Connect adjacent sectors'),true,:check],
        [_('Enable stone'),false,:check]]
      fields.concat([[_('Minimum players'),2,2..8],[_('Maximum players'),2,2..8]]) if mode==0
      loop do
        values=ask(fields,_('Create map')) do |form,controls|
          terrain,plots=controls.values_at(6,7)
          saved_plots=nil
          update=proc do
            type=types.fetch(terrain.index)
            if Terrain::LAND.include?(type) && !MapProject::CROSSINGS.include?(type.to_s)
              plots.set_text(saved_plots) if saved_plots
              saved_plots=nil
              form.show(plots)
            else
              saved_plots ||= plots.text.to_s.dup
              plots.set_text('0')
              form.hide(plots)
            end
          end
          terrain.on(:move,&update)
          update.call
        end
        return unless values
        name,author,w,h,m,limit,t,plots,paths,stone,low,high=values
        if low && low>high
          message(_('The minimum cannot exceed the maximum.'))
          fields.each_with_index { |f,i| f[1]=values[i] }
          next
        end
        if name_taken?(name,names)
          fields.each_with_index { |f,i| f[1]=values[i] }
          next
        end
        return MapProject.build(name:name,author:author,width:w,height:h,metres:m,limit:limit,
          terrain:types[t].to_s,plots:plots,paths:paths,stone:stone,mission:mode==1,minimum:low||1,players:high||1)
      end
    end

    def copy_project(names=[])
      maps=MapCatalog.choices(8)
      index=choose(_('Copy one layout and up to eight starting sides without scripts'),maps.map(&:last))
      return unless index
      id=maps[index].first
      name=MapCatalog.title(id)
      loop do
        values=ask([[_('Map name'),name]],_('Create map'))
        return unless values
        name=values.first
        return MapProject.template(id,name:name,author:@account) unless name_taken?(name,names)
      end
    end

    def save
      return false unless @valid.call
      return false unless storage { @valid.call && @library.save(@project) }
      @dirty=false
      true
    rescue IOError,SystemCallError,JSON::ParserError
      @dirty=true
      message(_('Save failed. Your changes are still open.'))
      false
    end

    def edit(project,new_file:)
      @project=project
      @explorer=@mark=@selection=@object=@next_object=nil
      @dirty=new_file
      @grid=DesignGrid.new(project.width,project.height,header:'',y:project.height-1,quiet:true)
      @grid.north_up=true
      bind_keys
      close=Button.new(_('Back'))
      form=GameRoomUI::Form.new([@grid,close],program:@program,quiet:true)
      form.extend(DesignRouting)
      form.close_unless(&@valid)
      form.cancel_button=close
      form.hide(close)
      close.on(:press) { @action=:close;form.resume }
      @grid.on(:move) { @object=@next_object=nil;refresh }
      @grid.on(:action) do |event|
        case event.first
        when :next,:previous then browse(event.first==:next ? 1 : -1)
        when :read then speak([@grid.coordinate_label,description].join('. '))
        when :meadow_position then read_meadow_position
        else @action=event.first;form.resume
        end
      end
      save if new_file
      @notice=_('Enter edits a sector. M opens the project menu. The grave key toggles exploration.')
      loop do
        refresh
        @grid.header=[@notice || project.data['name'],@explorer ? _('Exploration') : nil].compact.join('. ')
        @notice=@action=nil
        form.wait
        break unless @valid.call && @action
        if @action==:close
          next unless choose(_('Leave the map editor?'),[_('No'),_('Yes')])==1
          break if !@dirty || save || confirm(_('Discard unsaved changes?').dup)
          next
        end
        begin
          perform(@action)
        rescue MapProject::BlockedPassage
          message(_('Remove the fortification from this passage first.'))
        rescue MapProject::Invalid
          message(_('This change exceeds the map limits.'))
        end
      end
    end

    def bind_keys
      {enter: :sector,m: :menu,b: :read,v: :meadow_position,tab: :next,[:tab,:shift]=>:previous,
       46=>:remove_object,192=>:explore,[:z,:control]=>:undo,[:y,:control]=>:redo,[:s,:control]=>:save,
       space: :mark,t: :test}.each { |key,action| @grid.bind_action(action,key:key) }
      @grid.index_map_keys
    end

    def at; @grid.y*@project.width+@grid.x; end
    def cell; @project.cells[at]; end
    def refresh; @grid.set_cell(@grid.x,@grid.y,description); end
    def area; @selection || [at]; end
    def owner_label(i); i>0 ? _('Player %{number}') % {number:i} : _('Neutral army %{number}') % {number:1-i}; end
    def resources; [_('Gold'),_('Timber'),_('Stone')].first(@project.data['stone'] ? 3 : 2); end
    def directions; [_('North'),_('East'),_('South'),_('West')]; end

    # Only explicitly placed units and buildings have an army row.
    # Starts (including their preset forces) are separate map settings.
    ObjectRow=Struct.new(:text,:army_index)
    def objects(shores:true)
      list=[]
      @project.players.each_with_index do |p,i|
        next unless p['start']==at
        list << ObjectRow.new("#{owner_label(i+1)}. "+(p['base'] ? _('Start with town hall and three workers') : _('Starting sector')))
      end
      @project.entry_claims.each do |owner,place,mode,value|
        next unless at==place
        text=_('Claim neutral army %{number} here') % {number:1-owner}
        text+='. '+claim_condition(owner,place,mode,value) if mode
        list << ObjectRow.new(text)
      end
      list << ObjectRow.new(_('Destination')) if @project.data['goal']==at
      cell['nodes'].each { |k,q| list<<ObjectRow.new("#{resources[k]} #{q}") }
      cell['army'].each_with_index { |row,i| list << ObjectRow.new(army_label(row),i) }
      if shores
        @project.shore_edges(at).each do |dest,i|
          list<<ObjectRow.new(_('Shore: %{direction}, towards %{place}') % {
            direction:directions[i],place:@project.coordinate(dest)})
        end
      end
      list
    end

    def description
      parts=[terrain_label(cell['type'].to_sym)]
      parts<<_('High ground') if cell['high']
      parts<<_('No flights') if (cell['mask'] & 4).zero?
      parts<<_('Meadows: %{count}') % {count:cell['plots']} if cell['plots']>0
      items=objects(shores:false)
      parts.concat(items.first(4).map(&:text))
      parts<<_('More objects: %{count}') % {count:items.size-4} if items.size>4
      parts<<_('%{speed} metres per second') % {speed:@explorer.pace(at)} if @explorer
      if (cell['mask']&1)!=0
        exits=@project.passages(at).each_with_index.filter_map { |kind,i| directions[i] if kind }
        parts<<(exits.empty? ? _('No land passages') : exits.join(', ')) unless @explorer
        if exits.empty?
          sides=@project.shore_edges(at).map { |_,i| directions[i].downcase }
          if sides.one?
            parts<<_('Shore to the %{direction}') % {direction:sides.first}
          elsif sides.size>1
            parts<<_('Shores to the %{directions} and %{last}') % {directions:sides[0...-1].join(', '),last:sides.last}
          end
        end
      end
      parts.join('. ')
    end
    def meadow_distance(offset)
      # Map coordinates are in hundredths of the sector width. Round only
      # the spoken value, using the actual size chosen for this project.
      cm=(offset.abs*100).round*@project.data['metres']
      whole,fraction=((cm+5)/10).divmod(10)
      if fraction.zero?
        n_('%{count} metre','%{count} metres',whole) % {count:whole}
      else
        _('%{whole}.%{fraction} metres') % {whole:whole,fraction:fraction}
      end
    end

    def meadow_offsets(point)
      x,y=Terrain.offset(point)
      return _('Sector centre') if x.zero? && y.zero?
      parts=[]
      unless x.zero?
        parts<<(x<0 ? _('%{distance} west') : _('%{distance} east')) % {distance:meadow_distance(x)}
      end
      unless y.zero?
        parts<<(y<0 ? _('%{distance} north') : _('%{distance} south')) % {distance:meadow_distance(y)}
      end
      parts.join(', ')
    end

    def selected_meadow(rows=objects)
      number=@object && @object-rows.size+1
      number if number && number.between?(1,cell['plots'])
    end

    def read_meadow_position
      number=selected_meadow
      return speak(_('Select a meadow with Tab.')) unless number
      speak(meadow_description(number,exact:true))
    end

    def meadow_description(number,exact:false)
      point=@project.feature_points(at).fetch(cell['nodes'].size+number-1)
      name=_('%{unit} %{number}') % {unit:label(:meadow),number:number}
      [name,exact ? meadow_offsets(point) : sector_direction(point)].join(', ')
    end

    def browse(delta)
      rows=objects
      size=rows.size+cell['plots']
      return speak(_('There are no objects here.')) if size.zero?
      # After Delete, Tab selects the successor and Shift+Tab the predecessor.
      # Neither is a deletion target until explicitly selected.
      @object=(@object ? @object+delta : @next_object.to_i+(delta>0 ? 0 : -1))%size
      @next_object=nil
      speak(rows[@object]&.text || meadow_description(@object-rows.size+1))
    end
  end
end
