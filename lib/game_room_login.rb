require_relative "game_room_table_client"
require "digest"

# Bind finite operations to the login that admitted them, not just to the
# account name (which can stay the same across two separate sign-ins).
class GameRoomLogin
  attr_reader :runtime, :user, :headers

  def self.capture(host)
    new(host.respond_to?(:app_runtime) ? host.app_runtime : nil)
  end

  # A startup update hands the request to a new runtime. Compare the login
  # alone there, without handing credentials or an old program object to it.
  def self.session_key
    return unless defined?(Session) && Session.respond_to?(:name)
    token = Session.token if Session.respond_to?(:token)
    [Session.name.to_s.downcase.freeze, Digest::SHA256.digest(token.to_s).freeze].freeze
  end

  def initialize(runtime)
    @runtime = runtime
    @user, @token = Session.name.to_s.dup.freeze, Session.token.to_s.dup.freeze
    @headers = {"X-Elten-Name"=>@user, "X-Elten-Token"=>@token}.freeze
    freeze
  end

  def current?(runtime)
    @runtime.equal?(runtime) && @user.casecmp?(Session.name.to_s) && @token == Session.token.to_s
  end

  def active?(host)
    !@user.empty? && current?(host.respond_to?(:app_runtime) ? host.app_runtime : nil)
  end

  def inspect; "#<GameRoomLogin>"; end

  class Changed < StandardError; end

  # A single SDK call may be one page, or one write of a multi-step save.
  # The host normally reads Session at request time. Pin the credentials as
  # well as checking both sides of each request so it cannot use a new login.
  class Client < GameRoomTableClient
    def initialize(client, host, login)
      super(client)
      @host, @login = host, login
    end

    def api_data(method, path, params = nil)
      raise Changed if @login.headers.fetch("X-Elten-Token").empty? || !@login.active?(@host)
      value = super(method, path, params, headers: @login.headers)
      raise Changed unless @login.active?(@host)
      value
    end
  end
end
