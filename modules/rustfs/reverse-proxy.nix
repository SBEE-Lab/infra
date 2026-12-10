{
  imports = [ ../acme/sync.nix ];

  acmeSyncer.mkReceiver = [
    {
      domain = "s3.sjanglab.org";
      user = "acme-sync-rustfs";
    }
  ];
}
