# frozen_string_literal: true

module Assinafy
  # Stateless argument checks shared by resources, class-level payload builders,
  # the client and the OAuth helpers.
  #
  # @api private
  module Validation
    PATH_SEGMENT  = /\A[A-Za-z0-9._~-]+\z/
    ZONED_ISO8601 = /\A\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-](?:[01]\d|2[0-3]):[0-5]\d)\z/

    module_function

    def zoned_timestamp(value, allow_date: true)
      return "#{value}T23:59:00Z" if allow_date && value.match?(/\A\d{4}-\d{2}-\d{2}\z/)

      value.match?(/(?:Z|[+-]\d{2}:\d{2})\z/) ? value : "#{value}Z"
    end

    def require_present(value, name)
      return value unless value.nil? || value.to_s.strip.empty?

      raise ValidationError.new("#{name} is required")
    end

    # A value is interpolated into a request path only when this holds, which
    # keeps `.`, `..` and separators from changing the route.
    def path_segment?(value)
      value.is_a?(String) && PATH_SEGMENT.match?(value) && value != '.' && value != '..'
    end

    def require_id(value, name)
      id = require_string(value, name)
      return id if path_segment?(id)

      raise ValidationError.new("#{name} contains invalid characters")
    end

    def require_string(value, name, max_length: nil)
      string = require_present(value, name)
      raise ValidationError.new("#{name} must be a String") unless string.is_a?(String)
      if max_length && string.length > max_length
        raise ValidationError.new("#{name} must be at most #{max_length} characters")
      end

      string
    end

    def require_tag_name(value)
      name = require_string(value, 'Tag name')
      if name.gsub(/[[:space:]]+/, ' ').strip.length > 64
        raise ValidationError.new('Tag name must be at most 64 characters after whitespace normalization')
      end

      name
    end

    # The API limits the stored size in bytes, and some characters take more bytes stored than in UTF-8.
    def require_message(value)
      return value if value.nil? || (value.is_a?(String) && value.bytesize <= 65_535)

      raise ValidationError.new('message must be a String of at most 65535 bytes')
    end

    def require_boolean(value, name)
      return value if [true, false].include?(value)

      raise ValidationError.new("#{name} must be true or false")
    end

    def require_payload(payload, name = 'Payload')
      raise ValidationError.new("#{name} must be a Hash") unless payload.is_a?(Hash)

      payload
    end

    def require_array(value, name)
      return value if value.is_a?(Array) && !value.empty?

      raise ValidationError.new("#{name} must be a non-empty Array")
    end

    def unique_ids!(ids, label)
      require_array(ids, label).each { |id| require_id(id, label) }
      raise ValidationError.new("#{label} must not contain duplicates") unless ids.uniq == ids

      ids
    end

    def require_one_of(value, allowed, name)
      return value if allowed.include?(value)

      raise ValidationError.new("#{name} must be one of: #{allowed.join(', ')}")
    end

    def require_integer(value, name, minimum, maximum = nil)
      return value if value.is_a?(Integer) && value >= minimum && (maximum.nil? || value <= maximum)

      range = maximum ? "between #{minimum} and #{maximum}" : "at least #{minimum}"
      raise ValidationError.new("#{name} must be an Integer #{range}")
    end

    def reject_unknown_keys!(hash, allowed, name)
      unknown = hash.keys - allowed
      raise ValidationError.new("Unknown #{name}: #{unknown.join(', ')}") unless unknown.empty?
    end
  end
  private_constant :Validation
end
