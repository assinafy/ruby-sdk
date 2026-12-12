# frozen_string_literal: true

module Assinafy
  module Resources
    # OAuth 2.1 token lifecycle and OpenID Connect userinfo.
    #
    # This is the server-side half of the authorization-code flow; the browser
    # half (PKCE pair, authorization URL) lives on {Assinafy::OAuth}. Use it
    # when an application acts *in a user's workspace with that user's
    # permission*, as opposed to `api_key:`/`token:`, which authenticate the
    # workspace or the user directly.
    #
    # Three behaviours set these routes apart from the rest of the API, and the
    # SDK handles each of them here:
    #
    # 1. **No envelope.** `/oauth/token`, `/oauth/revoke` and `/oauth/userinfo`
    #    answer with flat JSON (RFC 6749 §5.1/§5.2, OIDC Core §5.3.2), never
    #    `{status, data, message}`. These methods return the body as-is.
    # 2. **No workspace credentials.** `/oauth/token` and `/oauth/revoke` are
    #    unauthenticated routes that identify the client through `client_id` in
    #    the body, so the SDK strips `X-Api-Key`/`Authorization` from them and
    #    posts that body form-encoded, as RFC 6749 and RFC 7009 define it.
    # 3. **OAuth-shaped errors.** A failure raises {Assinafy::OAuthError}, which
    #    carries `error` and `error_description` separately.
    #
    # An OAuth access token never reaches billing, account lifecycle, credential
    # management or admin surfaces, whatever scopes it holds. A request missing
    # a scope answers `403` with `WWW-Authenticate: Bearer
    # error="insufficient_scope"` naming it; on every resource, the SDK puts
    # that header in {Assinafy::Error#context} under `:www_authenticate`. Treat
    # it as a prompt to reconnect with that scope added, not as a retry; a `403`
    # without it means another workspace, the user's role, or an area OAuth
    # tokens never reach.
    #
    # @example End-to-end: exchange a callback code, then act as the user
    #   tokens = Assinafy::Client.new.oauth.exchange_code(
    #     code:          params.fetch('code'),
    #     client_id:     ENV.fetch('ASSINAFY_CLIENT_ID'),
    #     code_verifier: session.delete(:assinafy_code_verifier),
    #     redirect_uri:  'https://app.example.com/oauth/callback'
    #   )
    #   access_token = tokens.fetch('access_token')
    #
    #   # The token works only in the workspace the user picked; store its id
    #   # next to the tokens.
    #   workspace_id = Assinafy::Client.new(token: access_token).accounts.list[:data].first.fetch('id')
    #
    #   user_client = Assinafy::Client.new(token: access_token, account_id: workspace_id)
    #   user_client.documents.list
    #
    # @see Assinafy::OAuth
    # @see https://api.assinafy.com.br/v1/docs
    class OAuthResource < BaseResource
      # Grant types the authorization server advertises.
      GRANT_TYPES = %w[authorization_code refresh_token urn:ietf:params:oauth:grant-type:token-exchange].freeze

      # Accepted `token_type_hint` values on {#revoke}.
      TOKEN_TYPE_HINTS = %w[access_token refresh_token].freeze

      # Path of the RFC 9728 protected-resource metadata document. Leading
      # slash on purpose: it sits at the host root, outside the `/v1` prefix
      # that `base_url` carries.
      PROTECTED_RESOURCE_METADATA_PATH = '/.well-known/oauth-protected-resource'

      # Exchange an authorization code for tokens (RFC 6749 §4.1.3 + PKCE).
      #
      # Call this on your OAuth callback, after checking that the returned
      # `state` and `iss` match the values you stored for this authorization
      # attempt (`iss` is the issuer of the authorization server it used,
      # {Assinafy::OAuth::AUTHORIZATION_SERVER} by default). The code is
      # single-use and expires 60 seconds after approval: exchange it at once,
      # and never retry. `code_verifier` must be the exact value whose
      # challenge was sent to {Assinafy::OAuth.authorization_url} — the SDK
      # validates its grammar locally, because the server reports a malformed
      # verifier as `invalid_grant`, indistinguishable from an expired code.
      #
      # @param code          [String] the `code` query parameter from the callback
      # @param client_id     [String] the registered client identifier
      # @param code_verifier [String] the PKCE verifier stored before redirecting
      # @param redirect_uri  [String, nil] must match the one sent to `/authorize`
      # @param client_secret [String, nil] confidential clients only; public
      #   clients authenticate with PKCE and are never issued a secret
      # @param resource      [String, nil] RFC 8707 resource indicator; when sent
      #   it must match the value sent to `/authorize`, or the server answers
      #   `invalid_target`
      # @return [Hash{String=>Object}] the flat token response
      # @raise [Assinafy::OAuthError] on `invalid_grant`, `invalid_client`,
      #   `invalid_target`, or `unsupported_grant_type`
      # @raise [Assinafy::ValidationError] when the verifier breaks RFC 7636's grammar
      #
      # @see POST /oauth/token
      #
      # @example Request and response
      #   client.oauth.exchange_code(
      #     code:          'authorization-code-from-callback',
      #     client_id:     'client-id',
      #     code_verifier: verifier,
      #     redirect_uri:  'https://app.example.com/oauth/callback'
      #   )
      #
      #   # Request body sent by the SDK, application/x-www-form-urlencoded
      #   # (no X-Api-Key/Authorization header):
      #   #   grant_type=authorization_code
      #   #   client_id=client-id
      #   #   code=authorization-code-from-callback
      #   #   code_verifier=<43-128 unreserved characters>
      #   #   redirect_uri=https://app.example.com/oauth/callback
      #   #
      #   # Response (flat, NOT enveloped):
      #   # {
      #   #   'access_token'  => 'access-token-placeholder',
      #   #   'token_type'    => 'Bearer',
      #   #   'expires_in'    => 3600,
      #   #   'refresh_token' => 'refresh-token-placeholder', # only with offline_access
      #   #   'scope'         => 'documents:read documents:write',
      #   #   'id_token'      => 'signed-jwt'                 # only with openid
      #   # }
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      def exchange_code(code:, client_id:, code_verifier:, redirect_uri: nil,
                        client_secret: nil, resource: nil)
        token(
          grant_type:    'authorization_code',
          client_id:     client_id,
          code:          code,
          code_verifier: code_verifier,
          redirect_uri:  redirect_uri,
          client_secret: client_secret,
          resource:      resource
        )
      end

      # Exchange a refresh token for a fresh access token (RFC 6749 §6).
      #
      # A refresh token only exists when `offline_access` was both requested and
      # consented. Without one, send the user through the authorization flow
      # again once the access token expires.
      #
      # Every refresh returns a new refresh token, valid for another 30 days,
      # and retires the one sent, so a connection ends only after 30 days
      # without a refresh. Reusing a retired refresh token ends the whole
      # connection. Store the new refresh and access tokens before using
      # either, and run one refresh at a time per connection.
      #
      # The SDK sends this request once and never retries it. After an
      # ambiguous failure (a timeout, a reset connection, a 5xx) the server may
      # have rotated the token without the response arriving: re-read the
      # stored token, and if it is still the one sent, never send it again —
      # ask the user to connect again. Proceed only if another worker has since
      # stored a different one. Only a failure that provably happened before
      # sending (DNS, a refused connection, a failed TLS handshake) is safe to
      # retry.
      #
      # @param refresh_token [String] the most recently issued refresh token
      # @param client_id     [String] the registered client identifier
      # @param client_secret [String, nil] confidential clients only
      # @param resource      [String, nil] RFC 8707 resource indicator; may repeat
      #   the value sent when authorizing, never change it (`invalid_target`)
      # @return [Hash{String=>Object}] the flat token response, always with a
      #   new `refresh_token`
      # @raise [Assinafy::OAuthError] `invalid_grant` when the refresh token is
      #   unknown, already used, expired, or revoked, or the user approved the
      #   app again with different permissions: the connection is over, so ask
      #   the user to connect again instead of retrying
      # @raise [Assinafy::Error] when a success carries no new refresh token
      #   (missing, blank, or the one sent): the one sent may already be
      #   retired, so handle it like `invalid_grant`
      #
      # @see POST /oauth/token
      #
      # @example Request and response
      #   client.oauth.refresh(refresh_token: stored_refresh_token, client_id: 'client-id')
      #
      #   # Request body sent by the SDK, application/x-www-form-urlencoded:
      #   #   grant_type=refresh_token
      #   #   client_id=client-id
      #   #   refresh_token=refresh-token-placeholder
      #   #
      #   # Response (flat, NOT enveloped):
      #   # {
      #   #   'access_token'  => 'new-access-token',
      #   #   'token_type'    => 'Bearer',
      #   #   'expires_in'    => 3600,
      #   #   'refresh_token' => 'new-refresh-token',
      #   #   'scope'         => 'documents:read'
      #   # }
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      def refresh(refresh_token:, client_id:, client_secret: nil, resource: nil)
        token(
          grant_type:    'refresh_token',
          client_id:     client_id,
          refresh_token: refresh_token,
          client_secret: client_secret,
          resource:      resource
        )
      end

      # Call the token endpoint directly.
      #
      # {#exchange_code} and {#refresh} cover ordinary marketplace clients.
      # RFC 8693 token exchange is reserved for Assinafy-provisioned internal
      # confidential clients; ordinary clients receive `invalid_client`.
      # The `refresh_token`
      # grant gets the same rotation check, and the same retry rules, as
      # {#refresh}.
      #
      # @param grant_type [String] a value from {GRANT_TYPES}
      # @param client_id  [String] the registered client identifier
      # @param params     [Hash] additional body parameters; nil values are dropped
      # @return [Hash{String=>Object}] the flat token response
      # @raise [Assinafy::OAuthError] on any non-2xx response
      # @raise [Assinafy::Error] when a `refresh_token` grant succeeds without a
      #   new refresh token
      # @raise [Assinafy::ValidationError] on an unsupported `grant_type`
      #
      # @see POST /oauth/token
      # @example Internal service-client token exchange
      #   client.oauth.token(
      #     grant_type: 'urn:ietf:params:oauth:grant-type:token-exchange',
      #     client_id: ENV.fetch('ASSINAFY_SERVICE_CLIENT_ID'),
      #     client_secret: ENV.fetch('ASSINAFY_SERVICE_CLIENT_SECRET'),
      #     subject_token: 'subject-access-token-placeholder',
      #     subject_token_type: 'urn:ietf:params:oauth:token-type:access_token',
      #     resource: 'https://api.assinafy.com.br'
      #   )
      #   # Form fields are the keyword arguments above. Response (flat):
      #   # { 'access_token' => 'exchanged-token-placeholder', 'token_type' => 'Bearer',
      #   #   'expires_in' => 600, 'scope' => 'documents:read',
      #   #   'issued_token_type' => 'urn:ietf:params:oauth:token-type:access_token' }
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      def token(grant_type:, client_id:, **params)
        grant = require_one_of(require_string(grant_type, 'Grant type'), GRANT_TYPES, 'Grant type')

        body = body_params(params.merge(grant_type: grant, client_id: require_string(client_id, 'Client ID')))
        validate_token_request!(body)
        label = 'Failed to exchange OAuth token'

        @logger.info("Requesting OAuth token (#{grant})")
        response = request(label) { http_post_form('oauth/token', body, workspace_auth: false) }
        tokens   = unwrap(response)
        unless tokens.is_a?(Hash) && tokens['access_token'].is_a?(String) && !tokens['access_token'].strip.empty? &&
               tokens['token_type'].to_s.casecmp?('Bearer')
          raise unexpected_response(label, 'an access token and Bearer token_type', response, tokens)
        end
        return tokens if grant != 'refresh_token' || rotated?(tokens, body['refresh_token'])

        raise unexpected_response(label, 'a new refresh token', response, tokens)
      end

      # Revoke an access or refresh token (RFC 7009).
      #
      # Call it when a user disconnects, with the refresh token in storage at
      # that moment, then delete the stored tokens. Revoking a refresh token
      # also invalidates the access tokens issued from it. Every token outcome
      # answers `200` — including a token that is unknown, already revoked or
      # rotated, or malformed — so the endpoint cannot be used to probe whether
      # a token exists, and revoking a stale copy can look successful while the
      # connection stays active. Only failed client authentication raises.
      #
      # @param token           [String] the access or refresh token to revoke
      # @param client_id       [String] the registered client identifier
      # @param token_type_hint [String, nil] `"access_token"` or `"refresh_token"`
      # @param client_secret   [String, nil] confidential clients only
      # @return [nil] the endpoint returns no body
      # @raise [Assinafy::OAuthError] `invalid_client` (401) only
      #
      # @see POST /oauth/revoke
      #
      # @example Revoke on disconnect
      #   client.oauth.revoke(
      #     token:           stored_refresh_token,
      #     client_id:       'client-id',
      #     token_type_hint: 'refresh_token'
      #   )
      #
      #   # Request body sent by the SDK, application/x-www-form-urlencoded
      #   # (no X-Api-Key/Authorization header):
      #   #   token=refresh-token-placeholder
      #   #   client_id=client-id
      #   #   token_type_hint=refresh_token
      #   #
      #   # Response: HTTP 200, empty body
      #   # => nil
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      def revoke(token:, client_id:, token_type_hint: nil, client_secret: nil)
        require_string(client_secret, 'Client secret') unless client_secret.nil?

        require_one_of(token_type_hint.to_s, TOKEN_TYPE_HINTS, 'Token type hint') unless token_type_hint.nil?

        body = body_params(
          token:           require_string(token, 'Token'),
          client_id:       require_string(client_id, 'Client ID'),
          token_type_hint: token_type_hint,
          client_secret:   client_secret
        )

        @logger.info('Revoking OAuth token')
        call_void('Failed to revoke OAuth token') do
          http_post_form('oauth/revoke', body, workspace_auth: false)
        end
      end

      # Fetch OpenID Connect claims about the user who authorized the token.
      #
      # Requires the `openid` scope; `name` additionally requires `profile` and
      # `email`/`email_verified` require `email`. Per OIDC Core §5.3.2 the
      # response is a flat claims object, never this API's envelope.
      #
      # Authenticate the client with the OAuth access token (`token:` on
      # {Assinafy::Client}).
      #
      # @return [Hash{String=>Object}] the claims
      # @raise [Assinafy::OAuthError] `401` when the token is missing or invalid,
      #   `403` when a scope is missing (the `WWW-Authenticate` header naming it
      #   is in {Assinafy::Error#context} under `:www_authenticate`)
      #
      # @see GET /oauth/userinfo
      #
      # @example Request and response
      #   Assinafy::Client.new(token: access_token).oauth.userinfo
      #
      #   # Request: GET /oauth/userinfo
      #   # Header:  Authorization: Bearer <access_token>
      #   #
      #   # Response (flat, NOT enveloped):
      #   # {
      #   #   'sub'            => 'd6zqpbyog2v3xvxerwn8la94',
      #   #   'name'           => 'Example User',     # requires the profile scope
      #   #   'email'          => 'user@example.com', # requires the email scope
      #   #   'email_verified' => true
      #   # }
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      def userinfo
        call('Failed to fetch OAuth userinfo') do
          http_get('oauth/userinfo')
        end
      end

      # Fetch this API's RFC 9728 protected-resource metadata.
      #
      # Names the authorization server(s) that can issue tokens for this API and
      # the scopes it accepts, so an integration discovers them rather than
      # hardcoding them. `scopes_supported` deliberately omits `offline_access`:
      # asking for a refresh token is a client concern, not something the
      # resource is protected by.
      #
      # Served from the host root, outside the `/v1` prefix, and without
      # credentials.
      #
      # @return [Hash{String=>Object}] the bare metadata object
      #
      # @raise [Assinafy::ApiError] on an unsuccessful API response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] on invalid required input
      # @see GET /.well-known/oauth-protected-resource
      #
      # @example Discover the authorization server
      #   metadata = client.oauth.protected_resource_metadata
      #
      #   # Response (bare metadata, NOT enveloped):
      #   # {
      #   #   'resource' => 'https://api.assinafy.com.br',
      #   #   'authorization_servers' => ['https://auth.assinafy.com.br'],
      #   #   'scopes_supported' => [
      #   #     'documents:read', 'documents:write', 'templates:read',
      #   #     'templates:write', 'account:read', 'webhooks:write', 'teams:read', 'teams:write',
      #   #     'openid', 'profile', 'email'
      #   #   ],
      #   #   'bearer_methods_supported' => ['header']
      #   # }
      #
      #   metadata.fetch('authorization_servers').first
      #   # => "https://auth.assinafy.com.br"
      def protected_resource_metadata
        call('Failed to fetch protected resource metadata') do
          http_get(PROTECTED_RESOURCE_METADATA_PATH, {}, workspace_auth: false)
        end
      end

      # Fetch the authorization server's RFC 8414 metadata.
      #
      # This is the document to start an integration from: it publishes the
      # authorization, token, revocation, userinfo and JWKS endpoints, the
      # supported scopes and grants, and the PKCE methods. It lives on the
      # authorization server host — not this API — so the SDK sends it without
      # credentials.
      #
      # @param url [String, nil] the metadata URL of a known authorization server. When omitted, the
      #   server is discovered: the first of {#protected_resource_metadata}'s `authorization_servers`,
      #   plus `/.well-known/oauth-authorization-server` (one extra request)
      # @return [Hash{String=>Object}] the bare metadata object
      # @raise [Assinafy::OAuthError] on an unsuccessful metadata response
      # @raise [Assinafy::NetworkError] on transport or TLS failure
      # @raise [Assinafy::ValidationError] when the given or discovered URL is not absolute HTTPS without
      #   userinfo or fragment
      # @see GET https://auth.assinafy.com.br/.well-known/oauth-authorization-server
      #
      # @example Discover endpoints instead of hardcoding them
      #   metadata = client.oauth.authorization_server_metadata
      #
      #   # Requests (no body, no X-Api-Key/Authorization header):
      #   #   GET /.well-known/oauth-protected-resource
      #   #   GET https://auth.assinafy.com.br/.well-known/oauth-authorization-server
      #
      #   # Response (bare metadata, NOT enveloped):
      #   # {
      #   #   'issuer' => 'https://auth.assinafy.com.br',
      #   #   'authorization_endpoint' => 'https://auth.assinafy.com.br/oauth/authorize',
      #   #   'token_endpoint' => 'https://api.assinafy.com.br/v1/oauth/token',
      #   #   'revocation_endpoint' => 'https://api.assinafy.com.br/v1/oauth/revoke',
      #   #   'userinfo_endpoint' => 'https://api.assinafy.com.br/v1/oauth/userinfo',
      #   #   'introspection_endpoint' => 'https://api.assinafy.com.br/v1/oauth/introspect',
      #   #   'jwks_uri' => 'https://auth.assinafy.com.br/.well-known/jwks.json',
      #   #   'scopes_supported' => %w[documents:read documents:write templates:read templates:write
      #   #                            account:read webhooks:write teams:read teams:write
      #   #                            openid profile email offline_access],
      #   #   'response_types_supported' => ['code'],
      #   #   'grant_types_supported' => ['authorization_code', 'refresh_token',
      #   #                               'urn:ietf:params:oauth:grant-type:token-exchange'],
      #   #   'code_challenge_methods_supported' => ['S256'],
      #   #   'token_endpoint_auth_methods_supported' => ['client_secret_post', 'none'],
      #   #   'authorization_response_iss_parameter_supported' => true,
      #   #   'client_id_metadata_document_supported' => true
      #   # }
      def authorization_server_metadata(url = nil)
        url ||= "#{discovered_authorization_server}/.well-known/oauth-authorization-server"
        absolute = Assinafy::OAuth.https_uri!(url, 'Authorization server metadata URL').to_s

        call('Failed to fetch authorization server metadata') do
          http_get(absolute, {}, workspace_auth: false)
        end
      end

      private

      def discovered_authorization_server
        servers = protected_resource_metadata
        servers = servers['authorization_servers'] if servers.is_a?(Hash)
        return servers.first.to_s.chomp('/') if servers.is_a?(Array) && servers.first.is_a?(String)

        raise Assinafy::Error.new('Protected resource metadata names no authorization server')
      end

      def validate_token_request!(body)
        case body['grant_type']
        when 'authorization_code'
          require_string(body['code'], 'Authorization code')
          Assinafy::OAuth.validate_code_verifier!(body['code_verifier'])
        when 'refresh_token'
          require_string(body['refresh_token'], 'Refresh token')
        else
          %w[client_secret subject_token resource].each { |key| require_string(body[key], key) }
          token_type = 'urn:ietf:params:oauth:token-type:access_token'
          unless body['subject_token_type'] == token_type &&
                 (body['requested_token_type'].nil? || body['requested_token_type'] == token_type)
            raise ValidationError.new('Token exchange only supports access_token token types')
          end
        end
        %w[redirect_uri client_secret resource scope].each do |key|
          require_string(body[key], key) unless body[key].nil?
        end
      end

      # OAuth routes report failures as RFC 6749 error objects rather than this
      # API's envelope, so they raise {OAuthError} (an {ApiError}, so existing
      # `rescue Assinafy::ApiError` handlers keep working).
      def error_class
        OAuthError
      end

      # A refresh retires the refresh token it sends. A success without a
      # different one leaves nothing to refresh with next time, and sending the
      # retired one again ends the whole connection.
      def rotated?(tokens, sent)
        replacement = tokens['refresh_token']
        replacement.is_a?(String) && !replacement.strip.empty? && replacement != sent
      end
    end
  end
end
