{
  lib,
  callPackage,
  symlinkJoin,
  makeWrapper,

  stalwartEnterprise ? false,
  withBundledWebui ? true,
  withBundledSpamFilter ? false,
}:
let
  unwrapped = callPackage ./unwrapped.nix { inherit stalwartEnterprise; };
  webui = callPackage ./webui.nix { };
  spam-filter = callPackage ./spam-filter.nix { };
in
symlinkJoin {
  pname = lib.removeSuffix "-unwrapped" unwrapped.pname;
  inherit (unwrapped) version;

  paths = [ unwrapped ];

  nativeBuildInputs = [ makeWrapper ];

  postBuild = ''
    wrapProgram $out/bin/stalwart \
      ${lib.optionalString withBundledWebui "--set-default STALWART_WEBUI_URL file://${webui}/webui.zip"} \
      ${lib.optionalString withBundledSpamFilter "--set-default STALWART_SPAM_FILTER_URL file://${spam-filter}/spam-filter-rules.json.gz"}

    rm $out/lib/systemd/system/stalwart.service
    substitute ${unwrapped.src}/resources/systemd/stalwart-mail.service $out/lib/systemd/system/stalwart.service \
      --replace-fail "__PATH__" "$out"
  '';

  passthru = {
    inherit unwrapped webui spam-filter;
    inherit (unwrapped) src;
    inherit (unwrapped) rocksdb;
  };

  inherit (unwrapped) meta;
}
