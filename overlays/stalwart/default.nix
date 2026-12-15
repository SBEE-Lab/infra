_final: prev: {
  # R2 rejects rust-s3 0.35 empty-body signatures on ranged GET and DELETE; drop after rust-s3 #459/#467 reach Stalwart.
  stalwart = prev.stalwart_0_15.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [
      ./return-empty-s3-blob-for-empty-range.patch
    ];

    cargoDeps =
      let
        rust-s3-r2-range-get-signing-fix = prev.fetchpatch {
          url = "https://github.com/durch/rust-s3/commit/4c7ed2b44d6fbf1ebdd401dd3a81c14d288cffb2.patch";
          relative = "s3";
          hash = "sha256-f4OBtd/XcERHSckluRh2ESTumygIMnEv7GMqPXT18QQ=";
        };
      in
      prev.runCommand "${old.pname}-${old.version}-vendor-rust-s3-r2-signing-fixes" { } ''
        cp -R ${old.cargoDeps} "$out"
        chmod -R u+w "$out/source-registry-0/rust-s3-0.35.1"
        cd "$out/source-registry-0/rust-s3-0.35.1"
        patch -p1 < ${rust-s3-r2-range-get-signing-fix}
        patch -p1 < ${./rust-s3-skip-delete-object-body-headers.patch}
        grep -F 'Command::GetObjectRange { .. } => {}' src/request/request_trait.rs
        grep -F 'Command::DeleteObject => {}' src/request/request_trait.rs
      '';
  });
}
