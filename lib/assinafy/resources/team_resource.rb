# frozen_string_literal: true

module Assinafy
  module Resources
    # Workspace teams and membership. Reads require teams:read, writes require an owner and teams:write.
    class TeamResource < BaseResource
      # @param account_id_override [String, nil] workspace ID
      # @return [Array<Hash>] teams ordered by name
      # @raise [ValidationError] for an invalid account ID
      # @raise [ApiError, NetworkError] on request failure
      # @see GET /accounts/{accountId}/teams
      # @example No body
      #   client.teams.list
      #   # => [{ 'id' => 'legal', 'name' => 'Legal', 'visibility' => 'team', 'member_ids' => [] }]
      def list(account_id_override = nil)
        call_array('Failed to list teams') { http_get(teams_path(account_id_override)) }
      end

      # @param payload [Hash] name (1–64 characters) and optional visibility (team or sender)
      # @param account_id_override [String, nil] workspace ID
      # @param options [Hash] the same fields as keywords
      # @option options [String] :idempotency_key sent as the Idempotency-Key header; reuse it after a lost
      #   response to get the team created by the first request instead of a second one
      # @return [Hash] created team
      # @raise [ValidationError] for invalid fields or account ID
      # @raise [ApiError, NetworkError] on request failure
      # @see POST /accounts/{accountId}/teams
      # @example JSON body
      #   client.teams.create(name: 'Legal', visibility: 'sender')
      #   # => { 'id' => 'legal', 'name' => 'Legal', 'visibility' => 'sender', 'member_ids' => [] }
      def create(payload = {}, account_id_override = nil, **options)
        params, headers = creation_request(payload, options)
        body = team_body(params, creating: true)
        path = teams_path(account_id_override)
        call('Failed to create team') { http_post(path, body, headers: headers) }
      end

      # @param team_id [String] existing team
      # @param payload [Hash] name and/or visibility
      # @param account_id_override [String, nil] workspace ID
      # @return [Hash] updated team
      # @raise [ValidationError] for invalid fields or IDs
      # @raise [ApiError, NetworkError] on request failure
      # @see PUT /accounts/{accountId}/teams/{teamId}
      # @example JSON body
      #   client.teams.update('legal', visibility: 'team')
      #   # => { 'id' => 'legal', 'name' => 'Legal', 'visibility' => 'team', 'member_ids' => [] }
      def update(team_id, payload, account_id_override = nil)
        body = team_body(payload, creating: false)
        call('Failed to update team') { http_put(team_path(team_id, account_id_override), body) }
      end

      # @param team_id [String] team to delete
      # @param account_id_override [String, nil] workspace ID
      # @param move_to [String, nil] destination ID, empty string for workspace-wide visibility,
      #   or nil to refuse deletion of a nonempty team
      # @return [Hash] deletion confirmation
      # @raise [ValidationError] for invalid IDs
      # @raise [ApiError, NetworkError] on request failure, including 409 for a nonempty team without a destination
      # @see DELETE /accounts/{accountId}/teams/{teamId}
      # @example Query team_id=finance, no body
      #   client.teams.delete('legal', move_to: 'finance')
      #   # => { 'deleted' => true }
      def delete(team_id, account_id_override = nil, move_to: nil)
        require_id(move_to, 'Destination team ID') unless move_to.nil? || move_to == ''
        call('Failed to delete team') { http_delete(team_path(team_id, account_id_override), { team_id: move_to }) }
      end

      # @param team_id [String] source team
      # @param destination [String, nil] destination ID or nil to make all contents workspace-visible
      # @param account_id_override [String, nil] workspace ID
      # @return [Hash] counts of documents, envelopes and templates moved
      # @raise [ValidationError] for invalid IDs
      # @raise [ApiError, NetworkError] on request failure
      # @see PUT /accounts/{accountId}/teams/{teamId}/move
      # @example Body {"team_id":null}
      #   client.teams.move('legal', nil)
      #   # => { 'documents' => 3, 'envelopes' => 1, 'templates' => 2 }
      def move(team_id, destination, account_id_override = nil)
        move_to_team("#{team_path(team_id, account_id_override)}/move", destination)
      end

      # @param team_id [String] existing team
      # @param user_ids [Array<String>] workspace members
      # @param account_id_override [String, nil] workspace ID
      # @return [Hash] team and credential visibility flags (empty credentials for OAuth apps)
      # @raise [ValidationError] for invalid IDs or an empty list
      # @raise [ApiError, NetworkError] on request failure
      # @see POST /accounts/{accountId}/teams/{teamId}/members
      # @example Body {"user_ids":["member"]}
      #   client.teams.add_members('legal', ['member'])
      #   # => { 'team' => { 'id' => 'legal', 'member_ids' => ['member'] }, 'credentials' => [] }
      def add_members(team_id, user_ids, account_id_override = nil)
        require_array(user_ids, 'user_ids').each { |id| require_id(id, 'User ID') }
        path = "#{team_path(team_id, account_id_override)}/members"
        call('Failed to add team members') { http_post(path, { user_ids: user_ids }) }
      end

      # @param team_id [String] existing team
      # @param user_id [String] member to remove
      # @param account_id_override [String, nil] workspace ID
      # @return [Hash] updated team
      # @raise [ValidationError] for invalid IDs
      # @raise [ApiError, NetworkError] on request failure
      # @see DELETE /accounts/{accountId}/teams/{teamId}/members/{userId}
      # @example No body
      #   client.teams.remove_member('legal', 'member')
      #   # => { 'id' => 'legal', 'name' => 'Legal', 'visibility' => 'team', 'member_ids' => [] }
      def remove_member(team_id, user_id, account_id_override = nil)
        path = "#{team_path(team_id, account_id_override)}/members/#{require_id(user_id, 'User ID')}"
        call('Failed to remove team member') { http_delete(path) }
      end

      private

      def teams_path(override)
        "accounts/#{account_id(override)}/teams"
      end

      def team_path(team_id, override)
        "#{teams_path(override)}/#{require_id(team_id, 'Team ID')}"
      end

      def team_body(payload, creating:)
        body = require_payload(payload).transform_keys(&:to_s)
        reject_unknown_keys!(body, %w[name visibility], 'team fields')
        require_string(body['name'], 'name', max_length: 64) if creating || body.key?('name') || body.empty?
        unless body['visibility'].nil? && (creating || !body.key?('visibility'))
          require_one_of(body['visibility'], %w[team sender], 'visibility')
        end
        body
      end
    end
  end
end
