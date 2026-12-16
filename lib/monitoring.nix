{ lib }:
let
  inherit (import ./units.nix) asMB;
  optionPathToString = lib.concatStringsSep ".";

  hasOption = options: path: lib.hasAttrByPath path options;

  componentId =
    value: lib.replaceStrings [ "." "@" "-" "/" ":" " " ] [ "_" "_" "_" "_" "_" "_" ] value;

  # Vector's minimum disk buffer size.
  diskBuffer = {
    type = "disk";
    max_size = 268435488;
    when_full = "block";
  };

  mkVectorRemoteWriteSink =
    { input, endpoint }:
    {
      type = "prometheus_remote_write";
      inputs = [ input ];
      inherit endpoint;
      batch.timeout_secs = 10;
      healthcheck.enabled = false;
      buffer = diskBuffer;
    };

  mkVectorLokiSink =
    {
      input,
      endpoint,
      labels,
      batch ? null,
    }:
    {
      type = "loki";
      inputs = [ input ];
      inherit endpoint labels;
      encoding.codec = "json";
      buffer = diskBuffer;
    }
    // lib.optionalAttrs (batch != null) {
      inherit batch;
    };

  routeValues =
    values: includeOther: otherValue:
    values ++ lib.optional (includeOther && !(builtins.elem otherValue values)) otherValue;

  routeInputName = name: value: "${name}_${componentId value}";

  mkVectorFieldFilters =
    {
      name,
      input,
      field,
      values,
      includeOther ? true,
      otherValue ? "other",
    }:
    let
      otherCondition = ''!includes(${builtins.toJSON values}, (to_string(.${field}) ?? ""))'';
    in
    lib.listToAttrs (
      map (value: {
        name = routeInputName name value;
        value = {
          type = "filter";
          inputs = [ input ];
          condition =
            if includeOther && value == otherValue then
              otherCondition
            else
              ''(to_string(.${field}) ?? "") == ${builtins.toJSON value}'';
        };
      }) (routeValues values includeOther otherValue)
    );

  mkVectorRoutedLokiSinks =
    {
      name,
      routeName ? name,
      endpoint,
      values,
      labelsFor,
      batch ? null,
      includeOther ? true,
      otherValue ? "other",
    }:
    lib.listToAttrs (
      map (value: {
        name = "${name}_${componentId value}_loki";
        value = mkVectorLokiSink {
          input = routeInputName routeName value;
          inherit endpoint batch;
          labels = labelsFor value;
        };
      }) (routeValues values includeOther otherValue)
    );

  mkVectorRoutedLokiPipeline =
    {
      name,
      input,
      field,
      values,
      endpoint,
      labelsFor,
      batch ? null,
      includeOther ? true,
      otherValue ? "other",
    }:
    {
      transforms = mkVectorFieldFilters {
        inherit
          name
          input
          field
          values
          includeOther
          otherValue
          ;
      };
      sinks = mkVectorRoutedLokiSinks {
        inherit
          name
          endpoint
          values
          labelsFor
          batch
          includeOther
          otherValue
          ;
      };
    };
in
{
  inherit
    hasOption
    componentId
    mkVectorLokiSink
    mkVectorRemoteWriteSink
    mkVectorFieldFilters
    mkVectorRoutedLokiSinks
    mkVectorRoutedLokiPipeline
    ;

  requireOption =
    {
      options,
      path,
      consumer,
      module ? null,
    }:
    {
      assertion = hasOption options path;
      message =
        "${consumer} requires NixOS option ${optionPathToString path}"
        + lib.optionalString (module != null) "; import ${module}";
    };

  mkGatusHttpCheck =
    {
      name,
      group,
      url,
    }:
    {
      inherit name group url;
    };

  mkSystemdJobSpec =
    {
      unit,
      jobClass,
      triggerKind,
      alertEnabled ? true,
      maxSuccessAgeSeconds ? null,
    }:
    {
      inherit
        unit
        jobClass
        triggerKind
        alertEnabled
        ;
    }
    // lib.optionalAttrs (maxSuccessAgeSeconds != null) {
      inherit maxSuccessAgeSeconds;
    };

  mkJournaldLokiPipeline =
    {
      name,
      hostName,
      endpoint,
      units,
      service ? name,
      maxBatchBytes ? asMB 1,
      batchTimeoutSecs ? 10,
    }:
    let
      routed = mkVectorRoutedLokiPipeline {
        name = "${name}_logs";
        input = "${name}_logs";
        field = "unit";
        values = units;
        inherit endpoint;
        includeOther = false;
        labelsFor = unit: {
          host = hostName;
          inherit service unit;
        };
        batch = {
          max_bytes = maxBatchBytes;
          timeout_secs = batchTimeoutSecs;
        };
      };
    in
    {
      sources."${name}_journald" = {
        type = "journald";
        include_units = units;
      };

      transforms = {
        "${name}_logs" = {
          type = "remap";
          inputs = [ "${name}_journald" ];
          source = ''
            .host = "${hostName}"
            .service = "${service}"
            .unit = to_string(._SYSTEMD_UNIT) ?? "unknown"
            .message = to_string(.message) ?? ""
          '';
        };
      }
      // routed.transforms;

      inherit (routed) sinks;
    };
}
