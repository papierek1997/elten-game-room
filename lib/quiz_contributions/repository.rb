# frozen_string_literal: true

require 'zlib'
require_relative 'model'

module GameRoomQuizContributions
  class Repository
    using GameRoomLocalization::Translations
    PREFIX = 'quiz-draft-'
    RECEIPT_PREFIX = 'quiz-sent-'

    # Native SDK only; these modules do not all forward managed task options.
    class RequestClient
      def initialize(client, token, check)
        @client, @token, @check = client, token, check
      end
      def api_data(method, path, params = nil)
        @check.call(@token)
        result = @client.api_data(method, path, params, timeout: 15, cancellation_token: @token)
        @check.call(@token)
        result
      end
      def api_payload(method, path, params = nil)
        @check.call(@token)
        result = @client.api_payload(method, path, params, timeout: 15, cancellation_token: @token)
        @check.call(@token)
        result
      end
      def api_binary_data(method, path, body, headers = {}, params = nil)
        @check.call(@token)
        result = @client.api_binary_data(method, path, body, headers, params, timeout: 30, cancellation_token: @token)
        @check.call(@token)
        result
      end
    end

    attr_reader :user
    def initialize(app_uuid:, user:, current_user:, client: nil, api: nil)
      @uuid, @user, @current_user = app_uuid, user.to_s.downcase, current_user
      @client, @api = client || EltenLink::Client.new, api || EltenLink::Apps
    end

    def request_client(token)
      RequestClient.new(@client, token, method(:check))
    end

    def self.snapshot_name(draft)
      return unless Model::UUID.match?(draft['id'].to_s) && Model::UUID.match?(draft['snapshot'].to_s)
      "#{PREFIX}#{draft['id']}-#{draft['snapshot']}.json.deflate"
    end

    def list(token: nil)
      rows = resources(token).list(timeout: 15, cancellation_token: token)
      check(token)
      rows.select do |resource|
        resource.resource.to_s.start_with?(PREFIX) && resource.uploader.to_s.casecmp?(@user)
      end.map do |resource|
        begin
          meta = metadata(resource)
          {'resource_id' => resource.id, 'resource_name' => resource.resource, 'id' => meta['id'],
            'title' => meta['title'], 'kind' => meta['kind'], 'language' => meta['language'], 'count' => meta['count']}
        rescue Invalid
          # Keep the bad entry visible and deletable only by explicit choice.
          # Its untrusted metadata must not hide the other account drafts.
          {'resource_id'=>resource.id, 'resource_name'=>resource.resource, 'damaged'=>true,
            'fingerprint'=>fingerprint(resource)}
        end
      end
    end

    def read(ref, token: nil)
      check(token)
      raise Invalid, _('The saved draft is damaged.') if ref['damaged']
      store = resources(token)
      resource = store.list(timeout: 15, cancellation_token: token).find { |r| r.id == ref.fetch('resource_id') }
      check(token)
      raise Unavailable, _('This draft is no longer on the server. Your open copy has not been changed.') unless resource
      meta = metadata(resource)
      raise Invalid, _('Invalid proposal.') unless meta['id'] == ref['id'] && resource.resource == ref['resource_name']
      download_draft(store, resource, meta, token).merge('resource_id' => resource.id, 'resource_name' => resource.resource)
    end

    def save(value, token: nil)
      content = Model.draft(value)
      name = self.class.snapshot_name(value)
      raise Invalid, _('Invalid proposal.') unless name
      bytes = Zlib::Deflate.deflate(JSON.generate(content))
      meta = JSON.generate('format' => 1, 'id' => content['id'], 'title' => Model.title(content),
        'language' => Model.language(content), 'kind' => content['kind'],
        'count' => content['items'].size, 'sha256' => Digest::SHA256.hexdigest(bytes))
      raise Invalid, _('This draft is too large.') if meta.bytesize > 1024
      store = resources(token)
      # Same names are NOT overwrites. Keep the operation name across a retry
      # so an upload with a lost response can be found and verified.
      existing = store.list(timeout: 15, cancellation_token: token).find { |r| r.resource == name && r.meta == meta }
      check(token)
      resource = existing || store.upload(name, bytes, meta: meta, timeout: 30, cancellation_token: token)
      result = content.merge('resource_id' => resource.id, 'resource_name' => name)
      confirmed = read(result, token: token)
      raise Invalid, _('The saved draft is damaged.') unless Model.draft(confirmed) == content
      if value['resource_id'] && value['resource_id'] != resource.id
        delete(value.slice('id', 'resource_id', 'resource_name'), token: token)
      end
      confirmed
    end

    def delete(ref, token: nil)
      pending_name = self.class.snapshot_name(ref) if ref.key?('items') && !ref['damaged']
      return true unless ref['resource_id'] || pending_name
      store = resources(token)
      rows = store.list(timeout: 15, cancellation_token: token)
      check(token)
      base = rows.find { |r| r.id == ref['resource_id'] } if ref['resource_id']
      verify_deletion_target!(base, ref) if base
      # An upload can commit before its reply reaches the editor. Verify the
      # exact operation and contents first; other edits of the same set stay.
      targets = [base].compact
      if pending_name
        pending = rows.select { |r| r.resource == pending_name && r.uploader.to_s.casecmp?(@user) }
        unless pending.empty?
          expected = Model.draft(ref)
          pending.each do |r|
            raise Invalid, _('Invalid proposal.') unless download_draft(store, r, metadata(r), token) == expected
          end
          targets.concat(pending)
        end
      end
      targets.uniq(&:id).each do |r|
        check(token)
        store.delete(r, timeout: 15, cancellation_token: token)
        check(token)
      end
      true
    end

    # Keep account-wide evidence before removing the sender's message. A
    # resumed draft on another computer must not send the same content again.
    def delivered?(key, token: nil)
      name, bytes = receipt(key)
      store = resources(token)
      rows = store.list(timeout: 15, cancellation_token: token)
      check(token)
      row = rows.find { |r| r.resource == name }
      return false unless row
      raise Invalid, _('Invalid delivery receipt.') unless row.uploader.to_s.casecmp?(@user) && row.filesize.to_i == bytes.bytesize
      actual = store.download(row, timeout: 15, cancellation_token: token)
      check(token)
      raise Invalid, _('Invalid delivery receipt.') unless actual.b == bytes.b
      true
    end

    def record_delivery(key, token: nil)
      return true if delivered?(key, token: token)
      name, bytes = receipt(key)
      resources(token).upload(name, bytes, meta: '', timeout: 30, cancellation_token: token)
      check(token)
      raise Unavailable, _('The delivery receipt could not be saved.') unless delivered?(key, token: token)
      true
    end

    def check(token = nil)
      token&.raise_if_cancelled!
      raise Unavailable, _('The signed-in account has changed.') if @user.empty? || @current_user.call.to_s.downcase != @user
    end

    private

    def download_draft(store, resource, meta, token)
      bytes = store.download(resource, timeout: 15, cancellation_token: token)
      check(token)
      raise Invalid, _('The saved draft is damaged.') unless Digest::SHA256.hexdigest(bytes) == meta['sha256']
      value = Model.draft(JSON.parse(inflate(bytes)))
      raise Invalid, _('The saved draft is damaged.') unless value['id'] == meta['id']
      value
    rescue JSON::ParserError, Zlib::Error
      raise Invalid, _('The saved draft is damaged.')
    end

    def verify_deletion_target!(resource, ref)
      raise Invalid, _('Invalid proposal.') unless resource.resource == ref['resource_name'] && resource.uploader.to_s.casecmp?(@user)
      unless ref['damaged']
        raise Invalid, _('Invalid proposal.') unless metadata(resource)['id'] == ref['id']
        return
      end
      raise Invalid, _('Invalid proposal.') unless resource.resource.to_s.start_with?(PREFIX) && fingerprint(resource) == ref['fingerprint']
      begin
        metadata(resource)
      rescue Invalid
        return # still the same damaged resource selected in the library
      end
      raise Invalid, _('Invalid proposal.')
    end

    def receipt(key)
      raise Invalid, _('Invalid delivery receipt.') unless /\A[0-9a-f]{64}\z/.match?(key.to_s)
      ["#{RECEIPT_PREFIX}#{key}.json", JSON.generate('format' => 1, 'author' => @user, 'submission_id' => key)]
    end

    def resources(token)
      check(token)
      @api.private_resources(@client, @uuid)
    end

    def metadata(resource)
      meta = JSON.parse(resource.meta.to_s)
      raise Invalid, _('The saved draft is damaged.') unless resource.resource.to_s.start_with?(PREFIX) &&
        resource.uploader.to_s.casecmp?(@user) && resource.filesize.to_i.between?(1, Model::MAX_BYTES) &&
        meta.is_a?(Hash) && meta['format'] == 1 && Model::UUID.match?(meta['id'].to_s) &&
        meta['title'].is_a?(String) && meta['title'].valid_encoding? && meta['language'].is_a?(String) &&
        %w[set question].include?(meta['kind']) && meta['count'].is_a?(Integer) && meta['count'].between?(0,Model::MAX_ITEMS) &&
        resource.resource.start_with?(PREFIX + meta['id'] + '-') && /\A[0-9a-f]{64}\z/.match?(meta['sha256'].to_s)
      meta
    rescue JSON::ParserError
      raise Invalid, _('The saved draft is damaged.')
    end

    def fingerprint(resource)
      # Damaged metadata need not be valid UTF-8. Hash exact length-prefixed
      # bytes, without serializing it back to JSON or losing invalid bytes.
      digest=Digest::SHA256.new
      [resource.id,resource.resource,resource.meta,resource.uploader,resource.filesize].each do |value|
        bytes=value.to_s.b
        digest << bytes.bytesize.to_s << ':' << bytes
      end
      digest.hexdigest
    end

    def inflate(bytes)
      raise Invalid, _('This draft is too large.') if bytes.bytesize > Model::MAX_BYTES
      stream = Zlib::Inflate.new
      result = ''.b
      begin
        stream.inflate(bytes) do |part|
          raise Invalid, _('This draft is too large.') if result.bytesize + part.bytesize > Model::MAX_BYTES
          result << part
        end
        raise Invalid, _('The saved draft is damaged.') unless stream.finished? && stream.total_in == bytes.bytesize
      ensure
        stream.close
      end
      result.force_encoding(Encoding::UTF_8)
    end
  end
end
