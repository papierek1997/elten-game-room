require_relative 'network_errors'

module GameRoomGames
  # A small account-private record outlives the table and each consumed save.
  # The first confirmed choice is authoritative for the entire Tower run.
  class KrowaTowerPublication
    CHOICES = %i[with_attempts without_attempts declined].freeze

    def initialize(resources, valid:)
      @resources, @valid = resources, valid
    end

    def choice(run_id)
      name = resource_name(run_id)
      row = in_account { @resources.list(timeout: 15) }.select { |item| item.resource == name }.min_by(&:id)
      return unless row

      CHOICES.find { |choice| choice.to_s == row.meta } || raise(IOError, 'Invalid Word Tower publication choice')
    end

    def remember(run_id, selected)
      raise ArgumentError, 'Invalid Word Tower publication choice' unless CHOICES.include?(selected)
      previous = choice(run_id)
      return previous if previous

      begin
        in_account { @resources.upload(resource_name(run_id), '1', meta: selected.to_s, timeout: 15) }
      rescue StandardError => error
        raise unless GameRoomNetworkErrors.read_after_uncertain_write?(error) && @valid.call
      end
      choice(run_id) || raise(IOError, 'Word Tower publication choice was not confirmed')
    end

    private

    def resource_name(run_id)
      raise ArgumentError, 'Invalid Word Tower run' unless /\A[0-9a-f]{64}\z/.match?(run_id.to_s)
      "krowa-tower-publication-#{run_id}"
    end

    def in_account
      raise IOError, 'The signed-in account has changed' unless @valid.call
      result = yield
      raise IOError, 'The signed-in account has changed' unless @valid.call
      result
    end
  end
end
