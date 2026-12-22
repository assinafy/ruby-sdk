# frozen_string_literal: true

# Static coverage matrix: current Assinafy v1 OpenAPI operations plus the five
# deployed template routes, each mapped to its SDK wrapper. This spec checks
# the committed inventory; it does not fetch or compare the remote OpenAPI file.
#
# OpenAPI reference: https://api.assinafy.com.br/v1/docs/openapi.json

RSpec.describe Assinafy::Client, type: :coverage_matrix do
  let(:endpoints) do
    [
      ['GET', '/accounts/{accountId}/document-retention',
       'AccountResource#document_retention'],
      ['PUT', '/accounts/{accountId}/document-retention',
       'AccountResource#update_document_retention'],
      ['GET', '/accounts/{accountId}/document-retention/hidden',
       'AccountResource#hidden_documents'],
      ['PUT', '/accounts/{accountId}/document-retention/hidden/{documentId}/restore',
       'AccountResource#restore_hidden_document'],
      ['GET', '/documents/{documentId}/retention',
       'DocumentResource#retention'],
      ['PUT', '/documents/{documentId}/retention/keep',
       'DocumentResource#keep'],
      ['GET', '/documents/{documentId}/signer-capacities',
       'DocumentResource#signer_capacities'],
      ['GET', '/documents/{documentId}/notification-history',
       'DocumentResource#notification_history'],
      ['PUT', '/documents/{documentId}/cancel',
       'DocumentResource#cancel'],
      ['GET', '/documents/{documentId}/watchers',
       'DocumentResource#watchers'],
      ['PUT', '/documents/{documentId}/watchers',
       'DocumentResource#set_watchers'],
      ['POST', '/documents/{documentId}/scheduled-sends',
       'AssignmentResource#schedule'],
      ['POST', '/accounts/{accountId}/scheduled-sends',
       'EnvelopeResource#schedule'],
      ['GET', '/accounts/{accountId}/scheduled-sends',
       'ScheduledSendResource#list'],
      ['PUT', '/accounts/{accountId}/scheduled-sends/{scheduledSendId}/cancel',
       'ScheduledSendResource#cancel'],
      ['PUT', '/accounts/{accountId}/scheduled-sends/{scheduledSendId}/send',
       'ScheduledSendResource#send_now'],
      ['POST', '/accounts/{accountId}/envelopes/{envelopeId}/signers/{signerId}/estimate-resend-cost',
       'EnvelopeResource#estimate_resend_cost'],

      # OAuth 2.1 / OpenID Connect
      ['POST',   '/oauth/token',
       'OAuthResource#token'],
      ['POST',   '/oauth/revoke',
       'OAuthResource#revoke'],
      ['GET',    '/oauth/userinfo',
       'OAuthResource#userinfo'],
      ['GET',    '/.well-known/oauth-protected-resource',
       'OAuthResource#protected_resource_metadata'],

      ['GET', '/accounts/{accountId}/customer',
       'AccountResource#identity'],
      ['PUT', '/accounts/{accountId}/customer',
       'AccountResource#update_identity'],
      ['PUT', '/documents/{documentId}/team',
       'DocumentResource#set_team'],
      ['PUT', '/accounts/{accountId}/envelopes/{envelopeId}/team',
       'EnvelopeResource#set_team'],
      ['PUT', '/signers/language',
       'SignerResource#set_language'],
      ['GET', '/signers/workflow',
       'SignerResource#workflow'],
      ['POST', '/signers/approve',
       'SignerResource#approve'],
      ['POST', '/signers/handoff',
       'SignerResource#handoff'],
      ['GET', '/documents/{documentId}/signers/{signerId}/replacement',
       'AssignmentResource#replacement_preview'],
      ['POST', '/documents/{documentId}/signers/{signerId}/replacement',
       'AssignmentResource#replace_signer'],
      ['GET', '/accounts/{accountId}/teams',
       'TeamResource#list'],
      ['POST', '/accounts/{accountId}/teams',
       'TeamResource#create'],
      ['PUT', '/accounts/{accountId}/teams/{teamId}',
       'TeamResource#update'],
      ['DELETE', '/accounts/{accountId}/teams/{teamId}',
       'TeamResource#delete'],
      ['PUT', '/accounts/{accountId}/teams/{teamId}/move',
       'TeamResource#move'],
      ['POST', '/accounts/{accountId}/teams/{teamId}/members',
       'TeamResource#add_members'],
      ['DELETE', '/accounts/{accountId}/teams/{teamId}/members/{userId}',
       'TeamResource#remove_member'],
      ['GET', '/accounts/{accountId}/members/{userId}/credentials',
       'AccountResource#member_credentials'],
      ['PUT', '/accounts/{accountId}/members/{userId}/credentials',
       'AccountResource#update_member_credentials'],

      # Accounts
      ['GET',    '/accounts',
       'AccountResource#list'],
      ['POST',   '/accounts',
       'AccountResource#create'],
      ['GET',    '/accounts/{account_id}',
       'AccountResource#get'],
      ['PUT',    '/accounts/{account_id}',
       'AccountResource#update'],
      ['DELETE', '/accounts/{account_id}',
       'AccountResource#delete'],
      ['GET',    '/accounts/{account_id}/theme',
       'AccountResource#theme'],
      ['GET',    '/accounts/{account_id}/stats',
       'AccountResource#stats'],
      ['GET',    '/accounts/{account_id}/logo',
       'AccountResource#download_logo'],
      ['POST',   '/accounts/{account_id}/logo',
       'AccountResource#upload_logo'],
      ['DELETE', '/accounts/{account_id}/logo',
       'AccountResource#delete_logo'],

      ['GET',    '/accounts/{account_id}/usage',
       'AccountResource#usage'],
      ['GET',    '/accounts/{account_id}/notification-policy',
       'AccountResource#notification_policy'],
      ['PUT',    '/accounts/{account_id}/notification-policy',
       'AccountResource#update_notification_policy'],
      ['GET',    '/accounts/{account_id}/embed-origins',
       'AccountResource#list_embed_origins'],
      ['POST',   '/accounts/{account_id}/embed-origins',
       'AccountResource#create_embed_origin'],
      ['PUT',    '/accounts/{account_id}/embed-origins/{origin_id}',
       'AccountResource#update_embed_origin'],
      ['DELETE', '/accounts/{account_id}/embed-origins/{origin_id}',
       'AccountResource#delete_embed_origin'],

      # Users (self)
      ['GET',    '/users/self',
       'UserResource#me'],
      ['GET',    '/users/self/stats',
       'UserResource#stats'],
      ['GET',    '/users/self/notification-preferences',
       'UserResource#notification_preferences'],
      ['PUT',    '/users/self/notification-preferences',
       'UserResource#update_notification_preferences'],

      ['GET',    '/users/self/push-preferences',
       'UserResource#push_preferences'],
      ['PUT',    '/users/self/push-preferences',
       'UserResource#update_push_preferences'],
      ['POST',   '/accounts/{account_id}/webhooks/endpoints/{endpoint_id}/test',
       'WebhookResource#test_endpoint'],

      # Signers — workspace CRUD
      ['POST',   '/accounts/{account_id}/signers',
       'SignerResource#create'],
      ['GET',    '/accounts/{account_id}/signers',
       'SignerResource#list'],
      ['GET',    '/accounts/{account_id}/signers/{signer_id}',
       'SignerResource#get'],
      ['PUT',    '/accounts/{account_id}/signers/{signer_id}',
       'SignerResource#update'],
      ['DELETE', '/accounts/{account_id}/signers/{signer_id}',
       'SignerResource#delete'],

      ['GET',    '/sign/theme',
       'SignerResource#theme'],
      ['GET',    '/sign/logo',
       'SignerResource#download_logo'],
      ['POST',   '/sign/certified-copy',
       'SignerDocumentResource#send_certified_copy'],
      ['GET',    '/signers/downloads/{token}',
       'SignerDocumentResource#download_certified_copy'],
      ['GET',    '/signers/downloads/{token}/pades',
       'SignerDocumentResource#download_certified_copy'],
      ['POST',   '/signers/downloads/{token}/resend',
       'SignerDocumentResource#resend_certified_copy'],

      # Signer self-service
      ['GET',    '/signers/self',
       'SignerResource#self_data'],
      ['GET',    '/signers/identity-verification',
       'SignerResource#identity_verification'],
      ['POST',   '/signers/identity-verification',
       'SignerResource#start_identity_verification'],
      ['PUT',    '/signers/accept-terms',
       'SignerResource#accept_terms'],
      ['PUT',    '/signers/stop-reminders',
       'SignerResource#stop_reminders'],
      ['POST',   '/verify',
       'SignerResource#verify_email'],
      ['PUT',    '/documents/{documentId}/signers/confirm-data',
       'SignerResource#confirm_data'],

      # Signature upload/download
      ['POST',   '/signature',
       'SignerResource#upload_signature'],
      ['GET',    '/signature/{type}',
       'SignerResource#download_signature'],

      # Documents
      ['GET',    '/documents/statuses',
       'DocumentResource#statuses'],
      ['GET',    '/accounts/{account_id}/documents',
       'DocumentResource#list'],
      ['GET',    '/accounts/{account_id}/documents/search',
       'DocumentResource#search'],
      ['POST',   '/accounts/{account_id}/documents',
       'DocumentResource#upload'],
      ['PATCH',  '/documents/{document_id}',
       'DocumentResource#rename'],
      ['POST',   '/accounts/{account_id}/templates/{template_id}/documents',
       'DocumentResource#create_from_template'],
      ['POST',   '/accounts/{account_id}/templates/{template_id}/documents/estimate-cost',
       'DocumentResource#estimate_cost_from_template'],
      ['GET',    '/documents/{document_id}',
       'DocumentResource#details'],
      ['DELETE', '/documents/{documentId}',
       'DocumentResource#delete'],
      ['GET',    '/documents/{document_id}/download/{artifact_name}',
       'DocumentResource#download'],
      ['GET',    '/documents/{document_id}/thumbnail',
       'DocumentResource#thumbnail'],
      ['GET',    '/documents/{document_id}/pages/{page_id}/download',
       'DocumentResource#download_page'],
      ['GET',    '/documents/{signature_hash}/verify',
       'DocumentResource#verify'],
      ['GET',    '/documents/{documentId}/activities',
       'DocumentResource#activities'],
      ['GET',    '/public/documents/{document_id}',
       'DocumentResource#public_info'],
      ['PUT',    '/public/documents/{document_id}/send-token',
       'DocumentResource#send_token'],
      ['GET',    '/accounts/{account_id}/documents/{document_id}/tags',
       'DocumentResource#list_tags'],
      ['PUT',    '/accounts/{account_id}/documents/{document_id}/tags',
       'DocumentResource#replace_tags'],
      ['POST',   '/accounts/{account_id}/documents/{document_id}/tags',
       'DocumentResource#append_tags'],
      ['DELETE', '/accounts/{account_id}/documents/{document_id}/tags/{tag_id}',
       'DocumentResource#detach_tag'],

      # Envelopes
      ['GET', '/accounts/{accountId}/envelopes',
       'EnvelopeResource#list'],
      ['POST', '/accounts/{accountId}/envelopes',
       'EnvelopeResource#create'],
      ['POST', '/accounts/{accountId}/envelopes/estimate-cost',
       'EnvelopeResource#estimate_cost'],
      ['GET', '/accounts/{accountId}/envelopes/{envelopeId}',
       'EnvelopeResource#get'],
      ['PATCH', '/accounts/{accountId}/envelopes/{envelopeId}',
       'EnvelopeResource#update'],
      ['DELETE', '/accounts/{accountId}/envelopes/{envelopeId}',
       'EnvelopeResource#delete'],
      ['GET', '/accounts/{accountId}/envelopes/{envelopeId}/activities',
       'EnvelopeResource#activities'],
      ['GET', '/accounts/{accountId}/envelopes/{envelopeId}/download/{artifactName}',
       'EnvelopeResource#download'],
      ['PUT', '/accounts/{accountId}/envelopes/{envelopeId}/cancel',
       'EnvelopeResource#cancel'],
      ['PUT', '/accounts/{accountId}/envelopes/{envelopeId}/signers/{signerId}/resend',
       'EnvelopeResource#resend_notification'],
      ['POST', '/accounts/{accountId}/envelopes/{envelopeId}/documents',
       'EnvelopeResource#add_document'],
      ['DELETE', '/accounts/{accountId}/envelopes/{envelopeId}/documents/{documentId}',
       'EnvelopeResource#remove_document'],

      # Contract tracking
      ['GET',    '/accounts/{account_id}/contracts',
       'ContractResource#list'],
      ['GET',    '/accounts/{account_id}/documents/{document_id}/contract',
       'ContractResource#get'],
      ['PUT',    '/accounts/{account_id}/documents/{document_id}/contract',
       'ContractResource#update'],
      ['GET',    '/accounts/{account_id}/documents/{document_id}/contract/related',
       'ContractResource#related'],
      ['POST',   '/accounts/{account_id}/documents/{document_id}/contract/renew',
       'ContractResource#renew'],
      ['POST',   '/accounts/{account_id}/documents/{document_id}/contract/terminate',
       'ContractResource#terminate'],

      # Templates
      ['GET',    '/accounts/{account_id}/templates',
       'TemplateResource#list'],
      ['GET',    '/accounts/{account_id}/templates/{template_id}',
       'TemplateResource#get'],
      ['PUT',    '/accounts/{account_id}/templates/{template_id}/team',
       'TemplateResource#set_team'],
      ['POST',   '/accounts/{account_id}/templates',
       'TemplateResource#create'],
      ['PUT',    '/accounts/{account_id}/templates/{template_id}',
       'TemplateResource#update'],
      ['DELETE', '/accounts/{account_id}/templates/{template_id}',
       'TemplateResource#delete'],
      ['GET',    '/accounts/{account_id}/templates/{template_id}/pages/{page_id}/download',
       'TemplateResource#download_page'],

      # Tags
      ['GET',    '/accounts/{account_id}/tags',
       'TagResource#list'],
      ['POST',   '/accounts/{account_id}/tags',
       'TagResource#create'],
      ['PUT',    '/accounts/{account_id}/tags/{tag_id}',
       'TagResource#update'],
      ['DELETE', '/accounts/{account_id}/tags/{tag_id}',
       'TagResource#delete'],

      ['POST',   '/documents/{documentId}/assignments/{assignmentId}/signers/{signerId}/embed-sessions',
       'AssignmentResource#create_embed_session'],
      ['POST',   '/embed/sessions/{token}/exchange',
       'AssignmentResource#exchange_embed_session'],

      # Assignments
      ['GET',    '/assignments',
       'AssignmentResource#list'],
      ['POST',   '/documents/{documentId}/assignments',
       'AssignmentResource#create'],
      ['POST',   '/documents/{documentId}/assignments/estimate-cost',
       'AssignmentResource#estimate_cost'],
      ['PUT',    '/documents/{documentId}/assignments/{assignmentId}/reset-expiration',
       'AssignmentResource#reset_expiration'],
      ['PUT',    '/documents/{documentId}/assignments/{assignmentId}/signers/{signerId}/resend',
       'AssignmentResource#resend_notification'],
      ['POST',   '/documents/{documentId}/assignments/{assignmentId}/signers/{signerId}/estimate-resend-cost',
       'AssignmentResource#estimate_resend_cost'],
      ['GET',    '/documents/{documentId}/assignments/{assignmentId}/signers/{signerId}/identity-verification',
       'AssignmentResource#identity_review'],
      ['GET',
       '/documents/{documentId}/assignments/{assignmentId}/signers/{signerId}/identity-verification/images/{name}',
       'AssignmentResource#identity_review_image'],
      ['POST',   '/documents/{documentId}/assignments/{assignmentId}/signers/{signerId}/identity-verification/review',
       'AssignmentResource#decide_identity_review'],
      ['GET',    '/sign',
       'AssignmentResource#signer_document'],
      ['POST',   '/documents/{documentId}/assignments/{assignmentId}',
       'AssignmentResource#sign'],
      ['PUT',    '/documents/{documentId}/assignments/{assignmentId}/reject',
       'AssignmentResource#decline'],
      ['GET',    '/documents/{documentId}/assignments/{assignmentId}/whatsapp-notifications',
       'AssignmentResource#whatsapp_notifications'],

      # Signer documents (signer-access-code authenticated)
      ['GET',    '/signers/{signer_id}/document',
       'SignerDocumentResource#current'],
      ['GET',    '/signers/{signer_id}/documents',
       'SignerDocumentResource#list'],
      ['GET',    '/signers/{signer_id}/documents/search',
       'SignerDocumentResource#search'],
      ['PUT',    '/signers/documents/sign-multiple',
       'SignerDocumentResource#sign_multiple'],
      ['PUT',    '/signers/documents/decline-multiple',
       'SignerDocumentResource#decline_multiple'],
      ['GET',    '/signers/{signer_id}/documents/{document_id}/download/{artifact_name}',
       'SignerDocumentResource#download'],

      # Fields
      ['POST',   '/accounts/{account_id}/fields',
       'FieldResource#create'],
      ['GET',    '/accounts/{account_id}/fields',
       'FieldResource#list'],
      ['GET',    '/accounts/{account_id}/fields/{field_id}',
       'FieldResource#get'],
      ['PUT',    '/accounts/{account_id}/fields/{field_id}',
       'FieldResource#update'],
      ['DELETE', '/accounts/{account_id}/fields/{field_id}',
       'FieldResource#delete'],
      ['POST',   '/accounts/{account_id}/fields/{field_id}/validate',
       'FieldResource#validate'],
      ['POST',   '/accounts/{account_id}/fields/validate-multiple',
       'FieldResource#validate_multiple'],
      ['GET',    '/field-types',
       'FieldResource#types'],

      # Webhooks
      ['GET',    '/accounts/{account_id}/webhooks/subscriptions',
       'WebhookResource#get'],
      ['PUT',    '/accounts/{account_id}/webhooks/subscriptions',
       'WebhookResource#register'],
      ['PUT',    '/accounts/{account_id}/webhooks/inactivate',
       'WebhookResource#inactivate'],
      ['GET',    '/webhooks/event-types',
       'WebhookResource#list_event_types'],
      ['GET',    '/accounts/{account_id}/webhooks',
       'WebhookResource#list_dispatches'],
      ['POST',   '/accounts/{account_id}/webhooks/{dispatch_id}/retry',
       'WebhookResource#retry_dispatch'],
      ['GET',    '/accounts/{account_id}/webhooks/endpoints',
       'WebhookResource#list_endpoints'],
      ['POST',   '/accounts/{account_id}/webhooks/endpoints',
       'WebhookResource#create_endpoint'],
      ['DELETE', '/accounts/{account_id}/webhooks/endpoints',
       'WebhookResource#delete_endpoint_by_url'],
      ['GET',    '/accounts/{account_id}/webhooks/endpoints/{endpoint_id}',
       'WebhookResource#get_endpoint'],
      ['PUT',    '/accounts/{account_id}/webhooks/endpoints/{endpoint_id}',
       'WebhookResource#update_endpoint'],
      ['DELETE', '/accounts/{account_id}/webhooks/endpoints/{endpoint_id}',
       'WebhookResource#delete_endpoint'],
      ['GET',    '/accounts/{account_id}/webhooks/endpoints/{endpoint_id}/secret',
       'WebhookResource#endpoint_secret'],
      ['POST',   '/accounts/{account_id}/webhooks/endpoints/{endpoint_id}/secret/rotate',
       'WebhookResource#rotate_endpoint_secret']
    ]
  end

  # Public methods that intentionally do NOT map 1:1 to an API route:
  # convenience helpers (computed client-side) and documented aliases.
  let(:non_endpoint_methods) do
    {
      'DocumentResource'       => %i[get fully_signed? signing_progress wait_until_ready activities_page],
      'SignerResource'         => %i[find_by_email validate_create!],
      # Workspace-credential variants of the signer document list/search routes.
      'SignerDocumentResource' => %i[document list_as_workspace search_as_workspace],
      'WebhookResource'        => %i[update],
      # exchange_code/refresh are the two grants of POST /oauth/token;
      # authorization_server_metadata is served by the authorization server
      # host, not by this API, so it has no operation in this contract.
      'OAuthResource'          => %i[exchange_code refresh authorization_server_metadata]
    }
  end

  # Aliases asserted to resolve to their canonical method, so alias drift fails CI.
  let(:aliases) do
    {
      'DocumentResource'       => { get: :details },
      'SignerDocumentResource' => { document: :current },
      'WebhookResource'        => { update: :register }
    }
  end

  it 'maps every listed operation to a public SDK method' do
    aggregate_failures do
      endpoints.each do |(verb, path, mapping)|
        class_name, method_name = mapping.split('#')
        klass = Assinafy::Resources.const_get(class_name)
        expect(klass.public_instance_methods(false)).to(
          include(method_name.to_sym),
          "#{verb} #{path} -> missing #{mapping}"
        )
      end
    end
  end

  it 'lists each operation once and shares only the certified-copy download wrapper' do
    operations = endpoints.map do |verb, path, _mapping|
      [verb, path.gsub(/\{[^}]+\}/, '{}')]
    end
    wrappers = endpoints.map(&:last)

    expect(operations).to eq(operations.uniq)
    expect(wrappers.tally.select { |_, count| count > 1 }).to eq('SignerDocumentResource#download_certified_copy' => 2)
  end

  it 'has no public endpoint wrapper missing from the coverage matrix' do
    by_class = endpoints.each_with_object(Hash.new { |h, k| h[k] = [] }) do |(_, _, m), acc|
      klass, meth = m.split('#')
      acc[klass] << meth.to_sym
    end

    aggregate_failures do
      Assinafy::Resources.constants.map(&:to_s).reject { |c| c == 'BaseResource' }.each do |class_name|
        klass     = Assinafy::Resources.const_get(class_name)
        mapped    = by_class[class_name]
        allowed   = non_endpoint_methods.fetch(class_name, [])
        unmapped  = klass.public_instance_methods(false) - mapped - allowed

        expect(unmapped).to(
          be_empty,
          "#{class_name} has public methods absent from the coverage matrix " \
          "(add a matrix row or list as a helper/alias): #{unmapped.inspect}"
        )
      end
    end
  end

  it 'keeps documented aliases pointing at their canonical methods' do
    aggregate_failures do
      aliases.each do |class_name, pairs|
        klass = Assinafy::Resources.const_get(class_name)
        pairs.each do |alias_name, canonical|
          expect(klass.instance_method(alias_name)).to(
            eq(klass.instance_method(canonical)),
            "#{class_name}##{alias_name} should alias ##{canonical}"
          )
        end
      end
    end
  end

  it 'has no orphan resource classes' do
    mapped_classes = endpoints.map { |(_, _, m)| m.split('#').first }.uniq.sort
    sdk_resources = Assinafy::Resources.constants
                                       .map(&:to_s)
                                       .reject { |c| c == 'BaseResource' }
                                       .sort

    expect(mapped_classes).to eq(sdk_resources)
  end
end
