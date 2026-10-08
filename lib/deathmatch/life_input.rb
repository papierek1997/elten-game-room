module GameRoomDeathmatch
  module LifeInput
    def idle_input(form, retain_mouse: true)
      active = retain_mouse && mouse_selected?(form) && !@field.modifiers_held? &&
        (!defined?($activecontrols) || !$activecontrols.is_a?(Array) || $activecontrols.include?(@field))
      clear_input(retain_mouse: active)
      @mouse.sample(active: active, enabled: false)
      {forward: 0, strafe: 0, turn: 0, aim: 0, fire: false, commands: []}
    end

    private

    def mouse_selected?(form)
      return false if @inactive || choosing? || !form
      return false if form.respond_to?(:game_room_background_help?) && form.game_room_background_help?
      form.fields[form.index] == @field && @spec.viewer != nil && !@spec.finished
    end
  end
end
