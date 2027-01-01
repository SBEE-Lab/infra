{ lib, ... }:
let
  port = 8100;
in
{
  imports = [ ./modules.nix ];

  services.agentgateway = {
    enable = true;
    settings = {
      config.standardAttributes.user = "apiKey.name";
      gateways.default.port = port;
      llm = {
        policies.apiKey = {
          mode = "strict";
          keys = lib.mapAttrsToList (name: client: {
            keyHash = client.hash;
            metadata.name = name;
            allowedModels = map (model: "local/${model}") client.models;
          }) (import ./clients.nix);
        };
        models = lib.mapAttrsToList (name: model: {
          name = "local/${name}";
          provider = "openAI";
          params = {
            baseUrl = "http://${model.address}:8000/v1";
            model = model.upstream;
          };
        }) (import ./models.nix);
      };
    };
  };

  networking.firewall.interfaces."tinc.naru".allowedTCPPorts = [ port ];
}
