{ hosts }:
let
  authentikOutpost = "http://${hosts.eta.wg-admin}:9000";
in
{
  locations = {
    "/outpost.goauthentik.io/auth/nginx" = {
      proxyPass = "${authentikOutpost}/outpost.goauthentik.io/auth/nginx";
      # The embedded outpost rejects duplicated Host/X-Forwarded-* headers with 400.
      recommendedProxySettings = false;
      extraConfig = ''
        internal;
        proxy_pass_request_body off;
        proxy_set_header Content-Length 0;
        proxy_set_header Host $host;
        proxy_set_header X-Original-URL $scheme://$host$request_uri;
        proxy_set_header X-Forwarded-Host $host;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header Authorization $http_authorization;
      '';
    };

    "/outpost.goauthentik.io" = {
      proxyPass = "${authentikOutpost}/outpost.goauthentik.io";
      recommendedProxySettings = false;
      extraConfig = ''
        proxy_set_header Host $host;
        proxy_set_header X-Original-URL $scheme://$host$request_uri;
        proxy_set_header X-Forwarded-Host $host;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header Authorization $http_authorization;
      '';
    };

    "@authentik_signin" = {
      extraConfig = ''
        internal;
        return 302 /outpost.goauthentik.io/start?rd=$scheme://$http_host$request_uri;
      '';
    };
  };

  protectLocation = ''
    auth_request /outpost.goauthentik.io/auth/nginx;
    auth_request_set $authentik_email $upstream_http_x_authentik_email;
    error_page 401 = @authentik_signin;
    proxy_set_header X-authentik-email $authentik_email;
  '';
}
