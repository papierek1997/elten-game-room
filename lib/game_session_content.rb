require 'json'
require 'digest'

module GameRoomSessionContent
  OPTION_KEY = '__table_content'.freeze
  REFERENCE_KEY = '__table_content_sha256'.freeze
  METADATA_KEY = 'game_content'.freeze
  MAX_BYTES = 4096
  Error = Class.new(ArgumentError)
  module_function

  def extract(text)
    options = JSON.parse(text)
    return [text, nil] unless options.is_a?(Hash) && options.key?(OPTION_KEY)
    payload = options.delete(OPTION_KEY)
    raise Error, 'Invalid table content' unless valid_payload?(payload)
    digest = Digest::SHA256.hexdigest(payload)
    if options.key?(REFERENCE_KEY) && options[REFERENCE_KEY] != digest
      raise Error, 'Table content does not match its reference'
    end
    options[REFERENCE_KEY] = digest
    [JSON.generate(options), {'sha256' => digest, 'payload' => payload.dup.freeze}.freeze]
  rescue JSON::ParserError
    [text, nil]
  end

  def wire(text, manifest)
    result, supplied = extract(text)
    options = JSON.parse(result)
    return result unless options.is_a?(Hash)
    reference = options[REFERENCE_KEY]
    return result unless reference || supplied
    unless valid?(manifest) && manifest['sha256'] == reference && (!supplied || supplied == manifest)
      raise Error, 'Table content is missing or changed; create a new table'
    end
    result
  rescue JSON::ParserError, TypeError
    text
  end

  def hydrate(text, manifest)
    options = JSON.parse(text)
    return text unless options.is_a?(Hash) && options.key?(REFERENCE_KEY)
    options.delete(OPTION_KEY)
    if valid?(manifest) && manifest['sha256'] == options[REFERENCE_KEY]
      options[OPTION_KEY] = manifest['payload']
      options.delete(REFERENCE_KEY)
    end
    JSON.generate(options)
  rescue JSON::ParserError, TypeError
    text
  end

  def valid?(manifest)
    manifest.is_a?(Hash) && manifest.keys.sort == %w[payload sha256] &&
      valid_payload?(manifest['payload']) && manifest['sha256'].is_a?(String) &&
      manifest['sha256'].match?(/\A[a-f0-9]{64}\z/) &&
      Digest::SHA256.hexdigest(manifest['payload']) == manifest['sha256']
  end

  def valid_payload?(payload)
    payload.is_a?(String) && payload.bytesize.between?(1, MAX_BYTES) &&
      payload.dup.force_encoding(Encoding::UTF_8).valid_encoding?
  end
end
