class DeathmatchMouseAPI
  attr_accessor :foreground, :position, :modified, :down, :center
  attr_reader :warps
  def initialize
    @foreground, @position, @center, @warps = 42, [12, 24], [500, 400], []
  end
  def modified?; !!@modified; end
  def left_down?; !!@down; end
  def centre(_hwnd); @center; end
  def warp(x, y); @position = [x, y]; @warps << @position; true; end
end

def deathmatch_mouse_host
  Module.new do
    class << self
      attr_reader :messages
      def hwnd; 42; end
      def window_proc(*args); (@messages ||= []) << args; 17; end
    end
  end
end
