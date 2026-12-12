locals {
  oidc_group_property_mappings = {
    headscale = {
      name       = "headscale-groups"
      scope_name = "groups"
      expression = <<-EOF
        return {
              "groups": [g.name for g in request.user.ak_groups.all()]
        }
      EOF
    }
    registry = {
      name       = "registry-groups"
      scope_name = "groups"
      expression = <<-EOF
        return {
              "groups": [g.name for g in request.user.ak_groups.all()]
        }
      EOF
    }
    nextcloud = {
      name       = "nextcloud-groups"
      scope_name = "groups"
      expression = <<-EOF
        GROUP_MAP = {
            "sjanglab-admins": "admin",
            "sjanglab-researchers": "researchers",
            "sjanglab-students": "students",
        }

        QUOTA_MAP = {
            "admin": "none",
            "researchers": "100 GB",
            "students": "15 GB",
        }
        DEFAULT_QUOTA = "5 GB"

        # Groups claim
        mapped_groups = [GROUP_MAP.get(g.name, g.name) for g in request.user.ak_groups.all()]

        # Quota - admin > researchers > students
        for group in ["admin", "researchers", "students"]:
            if group in mapped_groups:
                quota = QUOTA_MAP[group]
                break
        else:
            quota = DEFAULT_QUOTA

        return {
            "groups": mapped_groups,
            "quota": quota,
        }
      EOF
    }
  }

  # Provider 2026.8 stores an empty grant list when grant_types is null, and
  # Authentik then rejects every authorization request.
  oidc_default_grant_types = ["authorization_code", "refresh_token"]

  oidc_default_property_mappings = [
    data.authentik_property_mapping_provider_scope.openid.id,
    data.authentik_property_mapping_provider_scope.email.id,
    data.authentik_property_mapping_provider_scope.profile.id,
  ]

  oidc_apps = {
    neko = {
      name            = "Neko"
      slug            = "neko"
      client_id       = "neko-rho"
      client_secret   = data.sops_file.neko_secrets.data["NEKO_OAUTH_CLIENT_SECRET"]
      client_type     = "confidential"
      sub_mode        = "hashed_user_id"
      meta_launch_url = "https://neko.sjanglab.org"
      allowed_redirect_uris = [
        {
          matching_mode     = "strict"
          redirect_uri_type = "authorization"
          url               = "https://neko.sjanglab.org/api/oauth/callback"
        },
      ]
      property_mappings = concat(
        local.oidc_default_property_mappings,
        [authentik_property_mapping_provider_scope.neko_role.id],
      )
    }
    bulwark = {
      name            = "Webmail"
      slug            = "bulwark"
      client_id       = "bulwark"
      client_secret   = data.sops_file.bulwark_secrets.data["BULWARK_OIDC_CLIENT_SECRET"]
      client_type     = "confidential"
      sub_mode        = "hashed_user_id"
      meta_launch_url = "https://mail.sjanglab.org"
      # Bulwark puts the UI locale in the callback path, one per shipped language.
      allowed_redirect_uris = [
        {
          matching_mode     = "regex"
          redirect_uri_type = "authorization"
          url               = "^https://mail\\.sjanglab\\.org/[a-zA-Z-]+/auth/callback$"
        },
      ]
      property_mappings = concat(
        local.oidc_default_property_mappings,
        [data.authentik_property_mapping_provider_scope.offline_access.id],
        values(authentik_property_mapping_provider_scope.stalwart)[*].id,
      )
    }
    headscale = {
      name            = "Headscale"
      slug            = "headscale"
      client_id       = "4HgENmoHd0zxoqKYX6FgC2EtVKM1djT5lWEFacER"
      client_secret   = data.sops_file.oidc_secrets.data["HEADSCALE_CLIENT_SECRET"]
      client_type     = "confidential"
      sub_mode        = "hashed_user_id"
      meta_hide       = true
      meta_launch_url = ""
      allowed_redirect_uris = [
        {
          matching_mode     = "strict"
          redirect_uri_type = "authorization"
          url               = "https://hs.sjanglab.org/oidc/callback"
        },
      ]
      group_property_mapping_keys = ["headscale"]
      property_mappings           = local.oidc_default_property_mappings
    }
    nextcloud = {
      name            = "Nextcloud"
      slug            = "nextcloud"
      client_id       = "4GdFUqIaLHa3Hx5VnMul6RU8iaJG8GqtUHXHjfqo"
      client_secret   = data.sops_file.oidc_secrets.data["NEXTCLOUD_CLIENT_SECRET"]
      client_type     = "confidential"
      sub_mode        = "user_email"
      meta_launch_url = ""
      allowed_redirect_uris = [
        {
          matching_mode     = "strict"
          redirect_uri_type = "authorization"
          url               = "https://cloud.sjanglab.org/apps/user_oidc/code"
        },
      ]
      group_property_mapping_keys = ["nextcloud"]
      property_mappings           = local.oidc_default_property_mappings
    }
    paperless = {
      name            = "Paperless"
      slug            = "paperless"
      client_id       = "paperless"
      client_secret   = data.sops_file.paperless_secrets.data["PAPERLESS_OIDC_CLIENT_SECRET"]
      client_type     = "confidential"
      sub_mode        = "hashed_user_id"
      meta_launch_url = "https://paperless.sjanglab.org/"
      allowed_redirect_uris = [
        {
          matching_mode     = "strict"
          redirect_uri_type = "authorization"
          url               = "https://paperless.sjanglab.org/accounts/oidc/authentik/login/callback/"
        },
      ]
      property_mappings = local.oidc_default_property_mappings
    }
    quorum = {
      name            = "Quorum"
      slug            = "quorum"
      client_id       = "quorum"
      client_secret   = ""
      client_type     = "public"
      sub_mode        = "hashed_user_id"
      meta_hide       = true
      meta_launch_url = ""
      # MCP clients listen on a loopback port of their choosing.
      allowed_redirect_uris = [
        {
          matching_mode     = "regex"
          redirect_uri_type = "authorization"
          url               = "^http://(localhost|127\\.0\\.0\\.1):[0-9]+/.*$"
        },
      ]
      property_mappings = concat(
        local.oidc_default_property_mappings,
        [authentik_property_mapping_provider_scope.quorum_slack.id],
      )
    }
    registry = {
      name            = "Container Registry"
      slug            = "registry"
      client_id       = "registry"
      client_secret   = data.sops_file.oidc_secrets.data["REGISTRY_CLIENT_SECRET"]
      client_type     = "confidential"
      sub_mode        = "hashed_user_id"
      meta_launch_url = "https://registry.sjanglab.org"
      allowed_redirect_uris = [
        {
          matching_mode     = "strict"
          redirect_uri_type = "authorization"
          url               = "https://registry.sjanglab.org/zot/auth/callback/oidc"
        },
      ]
      group_property_mapping_keys = ["registry"]
      property_mappings           = local.oidc_default_property_mappings
    }
    rustfs = {
      name            = "RustFS"
      slug            = "rustfs"
      client_id       = "rustfs"
      client_secret   = data.sops_file.rustfs_secrets.data["RUSTFS_OIDC_CLIENT_SECRET"]
      client_type     = "confidential"
      sub_mode        = "hashed_user_id"
      meta_launch_url = "https://s3.sjanglab.org/rustfs/console/"
      allowed_redirect_uris = [
        {
          matching_mode     = "strict"
          redirect_uri_type = "authorization"
          url               = "https://s3.sjanglab.org/rustfs/admin/v3/oidc/callback/authentik"
        },
      ]
      property_mappings = concat(
        local.oidc_default_property_mappings,
        [authentik_property_mapping_provider_scope.rustfs_policy.id],
      )
    }
    vaultwarden = {
      name            = "Vaultwarden"
      slug            = "vaultwarden"
      client_id       = "OfBSHOHF0txEZzpJgZAIahUAjfHSQQ18xNWGwyNV"
      client_secret   = data.sops_file.oidc_secrets.data["VAULTWARDEN_CLIENT_SECRET"]
      client_type     = "confidential"
      sub_mode        = "hashed_user_id"
      meta_launch_url = "https://vault.sjanglab.org"
      allowed_redirect_uris = [
        {
          matching_mode     = "strict"
          redirect_uri_type = "authorization"
          url               = "https://vault.sjanglab.org/identity/connect/oidc-signin"
        },
      ]
      property_mappings = concat(
        local.oidc_default_property_mappings,
        [data.authentik_property_mapping_provider_scope.offline_access.id],
      )
    }
  }
}

resource "authentik_property_mapping_provider_scope" "oidc_group" {
  for_each = local.oidc_group_property_mappings

  name       = each.value.name
  scope_name = each.value.scope_name
  expression = each.value.expression
}

# The Slack member id is the identifier of the user's Slack source
# connection, which every account that can sign in has. Without one the claim
# is absent and quorum shows no channels.
resource "authentik_property_mapping_provider_scope" "quorum_slack" {
  name       = "quorum-slack"
  scope_name = "slack"
  expression = <<-EOF
    connection = request.user.usersourceconnection_set.filter(source__slug="slack").first()
    return {"slack_user_id": connection.identifier} if connection else {}
  EOF
}

# RustFS takes policy names only from this claim; without it a login gets none.
resource "authentik_property_mapping_provider_scope" "rustfs_policy" {
  name       = "rustfs-policy"
  scope_name = "rustfs"
  expression = <<-EOF
    if ak_is_group_member(request.user, name="sjanglab-admins"):
        return {"rustfs_policy": ["consoleAdmin"]}
    return {}
  EOF
}

# Stalwart accepts a Bulwark token only with one of these scopes and names the
# mailbox after its mail_name; Bulwark makes app passwords only with all of them.
# mail_name is the Slack email's local part, withheld when another user shares it
# so that two people never open the same mailbox, or when it names a shared mailbox.
# mail_groups is always present, so Stalwart drops memberships the user lost.
resource "authentik_property_mapping_provider_scope" "stalwart" {
  for_each = {
    mail      = "urn:ietf:params:oauth:scope:mail"
    contacts  = "urn:ietf:params:oauth:scope:contacts"
    calendars = "urn:ietf:params:oauth:scope:calendars"
    files     = "urn:ietf:params:oauth:scope:files"
    security  = "urn:stalwart:oauth:scope:security"
  }

  name       = "stalwart-${each.key}"
  scope_name = each.value
  expression = each.key == "mail" ? local.stalwart_mail_name : "return {}"
}

locals {
  stalwart_mail_name = <<-EOF
    from authentik.core.models import User

    MAILBOXES = {
        "sjanglab-admins": "infra",
        "sjanglab-orders": "orders",
        "sjanglab-receipts": "receipts",
    }
    RESERVED = {"infra", "orders", "receipts", "postmaster", "abuse"}

    local, at, _ = (request.user.email or "").strip().lower().partition("@")
    if not local or not at or local in RESERVED:
        return {}
    if User.objects.filter(email__istartswith=f"{local}@").exclude(pk=request.user.pk).exists():
        return {}
    groups = {MAILBOXES[g.name] for g in request.user.ak_groups.all() if g.name in MAILBOXES}
    return {"mail_name": local, "mail_groups": sorted(groups)}
  EOF
}

resource "authentik_provider_oauth2" "oidc" {
  for_each = local.oidc_apps

  name                       = each.value.name
  authorization_flow         = data.authentik_flow.authorization_explicit.id
  invalidation_flow          = data.authentik_flow.invalidation.id
  client_id                  = each.value.client_id
  client_secret              = each.value.client_secret
  client_type                = each.value.client_type
  grant_types                = lookup(each.value, "grant_types", local.oidc_default_grant_types)
  sub_mode                   = each.value.sub_mode
  issuer_mode                = "per_provider"
  include_claims_in_id_token = true
  signing_key                = data.authentik_certificate_key_pair.self_signed.id
  access_code_validity       = "minutes=1"
  access_token_validity      = "minutes=5"
  refresh_token_validity     = "days=30"
  refresh_token_threshold    = "hours=1"
  allowed_redirect_uris      = each.value.allowed_redirect_uris
  property_mappings = concat(
    compact([
      for key in lookup(each.value, "group_property_mapping_keys", []) : try(authentik_property_mapping_provider_scope.oidc_group[key].id, "")
    ]),
    each.value.property_mappings,
  )

  lifecycle {
    precondition {
      condition     = length(each.value.client_secret) <= 255
      error_message = "Authentik OAuth2 client_secret must be 255 characters or less."
    }
  }
}

resource "authentik_application" "oidc" {
  for_each = local.oidc_apps

  name               = each.value.name
  slug               = each.value.slug
  protocol_provider  = authentik_provider_oauth2.oidc[each.key].id
  policy_engine_mode = "any"
  meta_hide          = lookup(each.value, "meta_hide", false)
  meta_launch_url    = each.value.meta_launch_url
}
