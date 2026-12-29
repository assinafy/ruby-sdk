# frozen_string_literal: true

require 'time'
require 'date'

module Assinafy
  # Small, stateless helpers shared across resources. Intentionally private
  # by convention — callers should reach for these via the resource methods,
  # not directly.
  module Utils
    MAX_NORMALIZATION_DEPTH = 100
    EMAIL_PATTERN = /\A[^\s@]+@[^\s@]+\.[^\s@]+\z/
    QUERY_KEY_MAP = {
      'access_token'       => 'access-token',
      'per_page'           => 'per-page',
      'signer_access_code' => 'signer-access-code'
    }.freeze
    BODY_KEY_MAP = {
      'signer_access_code' => 'signer-access-code',
      'verification_code'  => 'verification-code'
    }.freeze
    private_constant :QUERY_KEY_MAP, :BODY_KEY_MAP

    class << self
      # Validate a spending ceiling without changing the caller's numeric representation.
      # @param value [Numeric, String, nil] a finite, nonnegative number of credits
      # @return [Numeric, String, nil] the unchanged value
      # @raise [ValidationError] on invalid credits
      # @example
      #   Assinafy::Utils.require_credit_ceiling('1.5') # => '1.5'
      def require_credit_ceiling(value)
        return nil if value.nil?

        raw = value.to_s.strip if value.is_a?(Numeric) || value.is_a?(String)
        decimal = /\A([+-]?)(\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?\z/.match(raw.to_s)
        return value if decimal && !(decimal[1] == '-' && decimal[2].match?(/[1-9]/)) &&
                        Float(raw, exception: false)&.finite?

        raise ValidationError.new('max_total_credits must be a finite nonnegative number')
      end

      # Validate a contact address without exposing it in error metadata.
      # @param email [String]
      # @param max_length [Integer] longest address the operation takes
      # @return [String] the unchanged address
      # @raise [ValidationError] on an invalid address
      # @example
      #   Assinafy::Utils.require_email('signer@example.com') # => 'signer@example.com'
      def require_email(email, max_length: 254)
        return email if email.is_a?(String) && email.length <= max_length && EMAIL_PATTERN.match?(email)

        raise ValidationError.new('Invalid email address')
      end

      # Validate an optional assignment deadline before creating remote resources.
      # @param value [String, Integer, nil] ISO 8601 date or timestamp, or Unix seconds.
      #   Missing offsets mean UTC. Zero, empty text and nil clear the deadline.
      # @return [String, Integer, nil] the unchanged deadline
      # @raise [ValidationError] on malformed or insufficiently future timestamps
      # @example
      #   Assinafy::Utils.require_expiration('2099-12-31T23:59:59Z') # => '2099-12-31T23:59:59Z'
      #   Assinafy::Utils.require_expiration(nil) # => nil
      def require_expiration(value)
        return value if [nil, '', '0'].include?(value) || value.eql?(0)

        if value.is_a?(Integer) || (value.is_a?(String) && value.match?(/\A\d+\z/))
          time = Time.at(value.to_i)
        else
          raise ArgumentError unless value.is_a?(String)

          zoned = Validation.zoned_timestamp(value)
          raise ArgumentError unless Validation::ZONED_ISO8601.match?(zoned)

          time = DateTime.iso8601(zoned).to_time
        end
        raise ArgumentError unless time.between?(Time.now + 3600, Time.at(4_294_967_295))

        value
      rescue ArgumentError, RangeError
        raise ValidationError.new('expires_at must be ISO 8601 or Unix seconds, 1 hour ahead to 2106-02-07T06:28:15Z')
      end

      # Unwrap an Assinafy envelope — a Hash with a numeric `status` and an
      # optional `data` key. Returns `data` (or nil) for 2xx, raises {ApiError}
      # otherwise, and passes through non-envelope bodies.
      #
      # @param body [Hash, Object]
      # @return [Object]
      def handle_assinafy_response(body)
        return body unless body.is_a?(Hash)
        return body unless body.key?('status')

        status = Integer(body['status'], exception: false)
        return body unless status

        if status >= 200 && status < 300
          body['data'] if body.key?('data')
        else
          raise ApiError.from_response(status, body)
        end
      end

      # Drop nil values (but keep `false`).
      #
      # @param hash [Hash, nil]
      # @return [Hash]
      def clean_params(hash)
        return {} if hash.nil?
        raise ValidationError.new('Parameters must be a Hash') unless hash.is_a?(Hash)

        hash.each_with_object({}) do |(key, value), result|
          result[key] = value unless value.nil?
        end
      end

      # Build a query-string Hash, translating the Ruby-friendly snake_case
      # aliases (`per_page`, `access_token`, `signer_access_code`) to the hyphenated forms documented in the
      # Assinafy API (e.g. `per_page` → `per-page`).
      #
      # @param hash [Hash, nil]
      # @return [Hash{String=>Object}]
      def query_params(hash)
        normalize_keys(clean_params(hash), QUERY_KEY_MAP)
      end

      # Build a body Hash, translating documented hyphenated body keys
      # (`signer-access-code`, `verification-code`) while passing everything
      # else through as-is.
      #
      # @param hash [Hash, nil]
      # @return [Hash{String=>Object}]
      def body_params(hash)
        normalize_keys(clean_params(hash), BODY_KEY_MAP)
      end

      private

      def normalize_keys(hash, key_map, seen = {}.compare_by_identity, depth = 0)
        if depth > MAX_NORMALIZATION_DEPTH || seen.key?(hash)
          raise ValidationError.new('Parameters are nested too deeply or contain a cycle')
        end

        seen[hash] = true
        hash.each_with_object({}) do |(key, value), result|
          result[normalize_key(key, key_map)] = normalize_value(value, key_map, seen, depth)
        end
      ensure
        seen.delete(hash)
      end

      def normalize_value(value, key_map, seen, depth)
        case value
        when Hash
          normalize_keys(value, key_map, seen, depth + 1)
        when Array
          normalize_array(value, key_map, seen, depth + 1)
        else
          value
        end
      end

      def normalize_array(array, key_map, seen, depth)
        if depth > MAX_NORMALIZATION_DEPTH || seen.key?(array)
          raise ValidationError.new('Parameters are nested too deeply or contain a cycle')
        end

        seen[array] = true
        array.map { |item| normalize_value(item, key_map, seen, depth) }
      ensure
        seen.delete(array)
      end

      def normalize_key(key, key_map)
        raw = key.to_s
        key_map.fetch(raw, raw)
      end
    end
  end
end
